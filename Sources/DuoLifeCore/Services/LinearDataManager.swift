import Foundation
import Observation
import SwiftUI

public struct LinearSubmitResult: Equatable, Sendable {
    public let kind: LinearCaptureKind
    public let title: String
    public let identifier: String?
    public let url: String
}

/// Linear 视图与 Magpie AI 录入的统一状态管理层
/// - 冷启动零 Keychain IPC（惰性读取 + 内存缓存）
/// - 本地磁盘快照 SWR 秒开 + 增量同步
/// - 预计算只读投影 `displaySections`（View 渲染层零 filter / 零 sort / 零 hex 解析）
/// - 乐观状态切换与回车零阻塞后台 AI 直投队列
@MainActor
@Observable
public final class LinearDataManager {
    public static let shared = LinearDataManager()

    private enum Keys {
        static let hasConfiguredAPIKey = "DuoLife.Linear.HasConfiguredAPIKey"
        static let magpieBaseURL = "DuoLife.Linear.MagpieBaseURL"
        static let magpieModel = "DuoLife.Linear.MagpieModel"
        static let showCompletedIssues = "DuoLife.Linear.ShowCompletedIssues"
        static let selectedTeamId = "DuoLife.Linear.SelectedTeamId"
    }

    private nonisolated static let cacheFileURL: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches
            .appendingPathComponent("com.xcai.DuoLife", isDirectory: true)
            .appendingPathComponent("linear_snapshot.json")
    }()

    private let apiClient = LinearAPIClient()
    private let aiService = MagpieLinearAIService()

    // MARK: - 配置状态
    public private(set) var hasAPIKey: Bool = false

    public var magpieBaseURL: String {
        didSet {
            UserDefaults.standard.set(magpieBaseURL, forKey: Keys.magpieBaseURL)
        }
    }

    public var magpieModel: String {
        didSet {
            UserDefaults.standard.set(magpieModel, forKey: Keys.magpieModel)
        }
    }

    /// 切换「含已完成」仅在内存中重建投影（<0.05ms，零网络请求）
    public var showCompletedIssues: Bool {
        didSet {
            UserDefaults.standard.set(showCompletedIssues, forKey: Keys.showCompletedIssues)
            if oldValue != showCompletedIssues {
                rebuildDisplaySections()
            }
        }
    }

    public var showAllProjects = false {
        didSet { rebuildDisplaySections() }
    }

    public var selectedTeamId: String? {
        didSet {
            if let selectedTeamId {
                UserDefaults.standard.set(selectedTeamId, forKey: Keys.selectedTeamId)
            } else {
                UserDefaults.standard.removeObject(forKey: Keys.selectedTeamId)
            }
            if oldValue != selectedTeamId {
                rebuildDisplaySections()
            }
        }
    }

    // MARK: - 运行期数据与预计算只读投影
    public private(set) var snapshot: LinearWorkspaceSnapshot?
    public private(set) var displaySections: [LinearTeamSection] = []
    public private(set) var isLoading: Bool = false
    public private(set) var errorMessage: String?
    public private(set) var lastSyncedAt: Date?
    public private(set) var availableModels: [MagpieModelOption] = []
    public private(set) var isLoadingModels: Bool = false
    public private(set) var modelLoadError: String?

    /// 回车零阻塞后台 AI 录入队列
    public private(set) var pendingCaptures: [LinearPendingCapture] = []

    /// 最近一次新建成功的反馈横幅
    public var lastSubmitResult: LinearSubmitResult?

    private var hasActivated: Bool = false
    private var refreshTask: Task<Void, Never>?

    public var teams: [LinearTeam] { snapshot?.teams ?? [] }
    public var projects: [LinearProject] { snapshot?.projects ?? [] }
    public var issues: [LinearIssue] { snapshot?.issues ?? [] }
    public var viewer: LinearViewer? { snapshot?.viewer }

    private init() {
        self.magpieBaseURL = UserDefaults.standard.string(forKey: Keys.magpieBaseURL)
            ?? MagpieLinearAIService.defaultBaseURL
        self.magpieModel = UserDefaults.standard.string(forKey: Keys.magpieModel)
            ?? MagpieLinearAIService.defaultModel
        self.showCompletedIssues = UserDefaults.standard.bool(forKey: Keys.showCompletedIssues)
        self.selectedTeamId = UserDefaults.standard.string(forKey: Keys.selectedTeamId)
        // 启动阶段不碰 Keychain（0 次 securityd IPC），仅读轻量布尔标记
        self.hasAPIKey = UserDefaults.standard.bool(forKey: Keys.hasConfiguredAPIKey)
    }

    // MARK: - Keychain 凭证管理（惰性后台加载 + 内存缓存）

    public func currentAPIKey() async -> String? {
        await Task.detached(priority: .userInitiated) {
            LinearKeychainStore.loadAPIKey()
        }.value
    }

    public func saveAPIKey(_ rawKey: String) throws {
        try LinearKeychainStore.saveAPIKey(rawKey)
        let configured = !LinearKeychainStore.normalizeAPIKey(rawKey).isEmpty
        hasAPIKey = configured
        UserDefaults.standard.set(configured, forKey: Keys.hasConfiguredAPIKey)
        errorMessage = nil
    }

    public func clearAPIKey() throws {
        try LinearKeychainStore.deleteAPIKey()
        hasAPIKey = false
        UserDefaults.standard.set(false, forKey: Keys.hasConfiguredAPIKey)
        snapshot = nil
        displaySections = []
        lastSyncedAt = nil
        errorMessage = nil
        pendingCaptures.removeAll()
        Self.clearDiskSnapshot()
    }

    // MARK: - SWR 激活与增量/全量同步

    /// 首次进入 Linear 视图时：~1ms 秒开本地磁盘快照，同时后台惰性读 Keychain 并按需增量校准
    public func refreshIfNeeded() async {
        if !hasActivated {
            hasActivated = true
            // 1. 优先从磁盘恢复快照实现毫秒级首屏
            if snapshot == nil, let cached = Self.loadSnapshotFromDisk() {
                applySnapshot(cached, persist: false)
            }
            // 2. 后台一次性校验 Keychain 并预热内存缓存（防止旧版本已存 Key 但未设 UserDefaults 标记）
            let key = await currentAPIKey()
            let configured = (key != nil)
            if hasAPIKey != configured {
                hasAPIKey = configured
            }
            UserDefaults.standard.set(configured, forKey: Keys.hasConfiguredAPIKey)
        }

        guard hasAPIKey else { return }
        if let lastSyncedAt, Date().timeIntervalSince(lastSyncedAt) < 120, snapshot != nil {
            return
        }
        await refresh(forceFull: false)
    }

    public func refresh(forceFull: Bool = false) async {
        // 合并并发刷新请求，避免连点 ⌘R 或重复切入造成重复请求
        if let existing = refreshTask {
            await existing.value
            return
        }

        let task = Task { [weak self] in
            guard let self else { return }
            await self.performRefresh(forceFull: forceFull)
        }
        refreshTask = task
        await task.value
        refreshTask = nil
    }

    private func performRefresh(forceFull: Bool) async {
        guard let apiKey = await currentAPIKey() else {
            hasAPIKey = false
            UserDefaults.standard.set(false, forKey: Keys.hasConfiguredAPIKey)
            return
        }
        hasAPIKey = true
        isLoading = true
        errorMessage = nil

        do {
            let canUseDelta: Bool = {
                guard !forceFull,
                      let current = snapshot,
                      !current.teams.isEmpty else { return false }
                // teams / workflow states 24 小时内复用缓存，仅同步变更的 issues 与 projects
                return Date().timeIntervalSince(current.teamsSyncedAt) < 86_400
            }()

            if canUseDelta, let current = snapshot {
                // 回拨 5 秒防止客户端/服务端时钟微差漏掉边缘变更
                let sinceDate = current.fetchedAt.addingTimeInterval(-5)
                let sinceISO = ISO8601DateFormatter().string(from: sinceDate)
                let delta = try await apiClient.fetchDelta(apiKey: apiKey, updatedSinceISO8601: sinceISO)
                let merged = current.mergingDelta(
                    projects: delta.projects,
                    updatedIssues: delta.issues,
                    syncedAt: Date()
                )
                applySnapshot(merged, persist: true)
            } else {
                let fetched = try await apiClient.fetchWorkspace(apiKey: apiKey)
                applySnapshot(fetched, persist: true)
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    // MARK: - 拉取 Magpie 可用模型列表

    public func refreshMagpieModels() async {
        isLoadingModels = true
        modelLoadError = nil
        do {
            availableModels = try await aiService.fetchAvailableModels(baseURL: magpieBaseURL)
        } catch {
            modelLoadError = error.localizedDescription
        }
        isLoadingModels = false
    }

    // MARK: - 回车零阻塞后台 AI 直投队列

    /// 按下回车后 <1ms 立即返回，在后台依次完成 Magpie 整理与 Linear 写入
    public func enqueueAICapture(rawText: String, preferredKind: LinearCaptureKind? = nil) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let item = LinearPendingCapture(rawText: trimmed, phase: .processingAI)
        pendingCaptures.insert(item, at: 0)

        Task { [weak self] in
            await self?.runPendingCapture(id: item.id, preferredKind: preferredKind)
        }
    }

    public func retryPendingCapture(id: UUID) {
        guard let idx = pendingCaptures.firstIndex(where: { $0.id == id }) else { return }
        if let existingDraft = pendingCaptures[idx].draft {
            pendingCaptures[idx].phase = .submittingLinear(title: existingDraft.title)
        } else {
            pendingCaptures[idx].phase = .processingAI
        }

        Task { [weak self] in
            await self?.runPendingCapture(id: id, preferredKind: nil)
        }
    }

    public func dismissPendingCapture(id: UUID) {
        pendingCaptures.removeAll { $0.id == id }
    }

    private func runPendingCapture(id: UUID, preferredKind: LinearCaptureKind?) async {
        guard let initial = pendingCaptures.first(where: { $0.id == id }) else { return }

        do {
            let draft: LinearAICaptureDraft
            if let cachedDraft = initial.draft {
                // 上次 AI 已整理完毕仅 Linear 写入失败，重试跳过 AI 避免重复消耗 token
                draft = cachedDraft
            } else {
                draft = try await generateDraftWithAI(
                    rawInput: initial.rawText,
                    preferredKind: preferredKind
                )
                if let idx = pendingCaptures.firstIndex(where: { $0.id == id }) {
                    pendingCaptures[idx].draft = draft
                    pendingCaptures[idx].phase = .submittingLinear(title: draft.title)
                }
            }

            _ = try await submitDraft(draft)
            pendingCaptures.removeAll { $0.id == id }
        } catch {
            if let idx = pendingCaptures.firstIndex(where: { $0.id == id }) {
                pendingCaptures[idx].phase = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: - AI 加工草稿（同时供手动/重试弹窗复用）

    public func generateDraftWithAI(
        rawInput: String,
        preferredKind: LinearCaptureKind?
    ) async throws -> LinearAICaptureDraft {
        if snapshot == nil, hasAPIKey {
            await refresh(forceFull: true)
        }
        guard let currentSnapshot = snapshot else {
            throw LinearAPIError.missingAPIKey
        }
        return try await aiService.generateDraft(
            rawInput: rawInput,
            preferredKind: preferredKind,
            snapshot: currentSnapshot,
            baseURL: magpieBaseURL,
            model: magpieModel
        )
    }

    /// 构造一份空白/兜底的手动草稿（当 Magpie 未运行或用户想直接手填时使用）
    public func makeBlankDraft(
        kind: LinearCaptureKind = .issue,
        teamId: String? = nil,
        projectId: String? = nil,
        initialTitle: String = ""
    ) -> LinearAICaptureDraft {
        let resolvedTeam = teams.first(where: { $0.id == (teamId ?? selectedTeamId) }) ?? teams.first
        let defaultState = resolvedTeam?.states.first(where: { $0.type == "backlog" })
            ?? resolvedTeam?.states.first(where: { $0.type == "unstarted" })
            ?? resolvedTeam?.sortedStates.first

        return LinearAICaptureDraft(
            kind: kind,
            teamId: resolvedTeam?.id ?? "",
            projectId: kind == .issue ? projectId : nil,
            stateId: kind == .issue ? defaultState?.id : nil,
            priority: 0,
            title: initialTitle,
            description: "",
            reasoning: nil
        )
    }

    // MARK: - 写入 Linear（创建 Issue / Project & 乐观状态更新）

    @discardableResult
    public func submitDraft(_ draft: LinearAICaptureDraft) async throws -> LinearSubmitResult {
        guard let apiKey = await currentAPIKey() else {
            throw LinearAPIError.missingAPIKey
        }
        let cleanedTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTitle.isEmpty else {
            throw LinearAPIError.graphQLError("标题不能为空")
        }

        switch draft.kind {
        case .issue:
            let created = try await apiClient.createIssue(
                apiKey: apiKey,
                teamId: draft.teamId,
                title: cleanedTitle,
                description: draft.description,
                projectId: draft.projectId,
                stateId: draft.stateId,
                priority: draft.priority,
                assigneeId: viewer?.id
            )
            if let current = snapshot {
                var updatedIssues = current.issues
                updatedIssues.insert(created, at: 0)
                let next = LinearWorkspaceSnapshot(
                    viewer: current.viewer,
                    teams: current.teams,
                    projects: current.projects,
                    issues: updatedIssues,
                    fetchedAt: Date(),
                    teamsSyncedAt: current.teamsSyncedAt
                )
                applySnapshot(next, persist: true)
            }
            let result = LinearSubmitResult(
                kind: .issue,
                title: created.title,
                identifier: created.identifier,
                url: created.url
            )
            lastSubmitResult = result
            return result

        case .project:
            let created = try await apiClient.createProject(
                apiKey: apiKey,
                name: cleanedTitle,
                description: draft.description,
                teamIds: [draft.teamId],
                leadId: viewer?.id,
                priority: draft.priority
            )
            if let current = snapshot {
                var updatedProjects = current.projects
                updatedProjects.insert(created, at: 0)
                let next = LinearWorkspaceSnapshot(
                    viewer: current.viewer,
                    teams: current.teams,
                    projects: updatedProjects,
                    issues: current.issues,
                    fetchedAt: Date(),
                    teamsSyncedAt: current.teamsSyncedAt
                )
                applySnapshot(next, persist: true)
            }
            let result = LinearSubmitResult(
                kind: .project,
                title: created.name,
                identifier: nil,
                url: created.url
            )
            lastSubmitResult = result
            return result
        }
    }

    /// 乐观更新状态（<0.5ms 立刻反馈 UI，后台提交 Linear，失败自动回滚）
    public func updateIssueState(issue: LinearIssue, to newState: LinearWorkflowState) async {
        guard issue.state.id != newState.id,
              let previous = snapshot,
              let apiKey = await currentAPIKey() else { return }

        // 1. 立即乐观写入本地内存与投影
        var optimisticIssues = previous.issues
        if let idx = optimisticIssues.firstIndex(where: { $0.id == issue.id }) {
            optimisticIssues[idx] = issue.withState(newState)
        }
        let optimisticSnapshot = LinearWorkspaceSnapshot(
            viewer: previous.viewer,
            teams: previous.teams,
            projects: previous.projects,
            issues: optimisticIssues,
            fetchedAt: previous.fetchedAt,
            teamsSyncedAt: previous.teamsSyncedAt
        )
        applySnapshot(optimisticSnapshot, persist: false)

        // 2. 后台落库并校准，失败时回滚
        do {
            let confirmed = try await apiClient.updateIssueState(
                apiKey: apiKey,
                issueId: issue.id,
                stateId: newState.id
            )
            if let current = snapshot {
                var syncedIssues = current.issues
                if let idx = syncedIssues.firstIndex(where: { $0.id == confirmed.id }) {
                    syncedIssues[idx] = confirmed
                }
                let confirmedSnapshot = LinearWorkspaceSnapshot(
                    viewer: current.viewer,
                    teams: current.teams,
                    projects: current.projects,
                    issues: syncedIssues,
                    fetchedAt: Date(),
                    teamsSyncedAt: current.teamsSyncedAt
                )
                applySnapshot(confirmedSnapshot, persist: true)
            }
        } catch {
            applySnapshot(previous, persist: false)
            errorMessage = "状态更新失败已自动恢复：\(error.localizedDescription)"
        }
    }

    /// 乐观移动任务至目标项目或灵感池（支持同 Team 与跨 Team 拖拽，失败自动回滚）
    public func moveIssue(
        issueId: String,
        toTeamId targetTeamId: String,
        projectId targetProjectId: String?
    ) async {
        guard let previous = snapshot,
              let currentIssue = previous.issues.first(where: { $0.id == issueId }) else { return }

        // 目标与当前完全一致时无需任何操作
        if currentIssue.teamId == targetTeamId && currentIssue.projectId == targetProjectId {
            return
        }

        guard let apiKey = await currentAPIKey() else { return }

        let isCrossTeam = currentIssue.teamId != targetTeamId
        let mappedState: LinearWorkflowState
        if isCrossTeam, let targetTeam = previous.teams.first(where: { $0.id == targetTeamId }) {
            mappedState = Self.resolveMappedState(from: currentIssue.state, to: targetTeam) ?? currentIssue.state
        } else {
            mappedState = currentIssue.state
        }

        // 1. 立即乐观更新内存快照与投影（<0.5ms 视觉反馈）
        var optimisticIssues = previous.issues
        if let idx = optimisticIssues.firstIndex(where: { $0.id == issueId }) {
            optimisticIssues[idx] = currentIssue.withAssignment(
                teamId: targetTeamId,
                projectId: targetProjectId,
                state: mappedState
            )
        }
        let optimisticSnapshot = LinearWorkspaceSnapshot(
            viewer: previous.viewer,
            teams: previous.teams,
            projects: previous.projects,
            issues: optimisticIssues,
            fetchedAt: previous.fetchedAt,
            teamsSyncedAt: previous.teamsSyncedAt
        )
        applySnapshot(optimisticSnapshot, persist: false)

        // 2. 后台提交 Linear GraphQL，成功校准（含跨 Team 新编号），失败回滚
        do {
            let confirmed = try await apiClient.updateIssueAssignment(
                apiKey: apiKey,
                issueId: issueId,
                teamId: isCrossTeam ? targetTeamId : nil,
                projectId: targetProjectId,
                stateId: isCrossTeam ? mappedState.id : nil
            )
            if let current = snapshot {
                var syncedIssues = current.issues
                if let idx = syncedIssues.firstIndex(where: { $0.id == confirmed.id }) {
                    syncedIssues[idx] = confirmed
                }
                let confirmedSnapshot = LinearWorkspaceSnapshot(
                    viewer: current.viewer,
                    teams: current.teams,
                    projects: current.projects,
                    issues: syncedIssues,
                    fetchedAt: Date(),
                    teamsSyncedAt: current.teamsSyncedAt
                )
                applySnapshot(confirmedSnapshot, persist: true)
            }
        } catch {
            applySnapshot(previous, persist: false)
            errorMessage = "移动任务归属失败已自动恢复：\(error.localizedDescription)"
        }
    }

    /// 跨 Team 移动时按状态类型优先映射到目标团队的对应工作流状态
    public static func resolveMappedState(
        from sourceState: LinearWorkflowState,
        to targetTeam: LinearTeam
    ) -> LinearWorkflowState? {
        if let sameName = targetTeam.states.first(where: {
            $0.name.caseInsensitiveCompare(sourceState.name) == .orderedSame
        }) {
            return sameName
        }
        if let sameType = targetTeam.states.first(where: { $0.type == sourceState.type }) {
            return sameType
        }
        return targetTeam.states.first(where: { $0.type == "backlog" })
            ?? targetTeam.sortedStates.first
    }

    /// 拖拽负载编码/解码（带前缀隔离，避免与日历待办事项的裸 ID 拖拽串台）
    public static let dragPayloadPrefix = "linear-issue:"

    public static func encodeIssueDragPayload(_ issueId: String) -> String {
        dragPayloadPrefix + issueId
    }

    public static func decodeIssueDragPayload(_ payload: String) -> String? {
        guard payload.hasPrefix(dragPayloadPrefix) else { return nil }
        let id = String(payload.dropFirst(dragPayloadPrefix.count))
        return id.isEmpty ? nil : id
    }

    // MARK: - 预计算投影核心引擎（O(I log I + P log P) 一次成型）

    private func applySnapshot(_ newSnapshot: LinearWorkspaceSnapshot, persist: Bool) {
        snapshot = newSnapshot
        lastSyncedAt = newSnapshot.fetchedAt
        if let selectedTeamId, !newSnapshot.teams.contains(where: { $0.id == selectedTeamId }) {
            self.selectedTeamId = nil
        }
        rebuildDisplaySections()

        if persist {
            Task.detached(priority: .utility) {
                Self.saveSnapshotToDisk(newSnapshot)
            }
        }
    }

    private func rebuildDisplaySections() {
        guard let snapshot else {
            displaySections = []
            return
        }
        displaySections = Self.buildDisplaySections(
            from: snapshot,
            selectedTeamId: selectedTeamId,
            showCompleted: showCompletedIssues,
            showAllProjects: showAllProjects
        )
    }

    public func projects(for teamId: String) -> [LinearProject] {
        projects.filter { $0.teamIds.contains(teamId) }
    }

    public func issues(for teamId: String, projectId: String?) -> [LinearIssue] {
        let filtered = issues.filter { issue in
            if !showCompletedIssues && issue.state.isCompletedOrCanceled {
                return false
            }
            return issue.teamId == teamId && issue.projectId == projectId
        }
        return Self.sortIssues(filtered)
    }

    public static func buildDisplaySections(
        from snapshot: LinearWorkspaceSnapshot,
        selectedTeamId: String?,
        showCompleted: Bool,
        showAllProjects: Bool = false
    ) -> [LinearTeamSection] {
        let targetTeams: [LinearTeam]
        if let selectedTeamId {
            let matched = snapshot.teams.filter { $0.id == selectedTeamId }
            targetTeams = matched.isEmpty ? snapshot.teams : matched
        } else {
            targetTeams = snapshot.teams
        }

        // 单遍扫描把所有可见 issue 按 (teamId, projectId) 归桶
        var unassignedByTeam: [String: [LinearIssue]] = [:]
        var byTeamAndProject: [String: [String: [LinearIssue]]] = [:]
        var visibleCountByTeam: [String: Int] = [:]

        for issue in snapshot.issues {
            if !showCompleted && issue.state.isCompletedOrCanceled {
                continue
            }
            visibleCountByTeam[issue.teamId, default: 0] += 1
            if let projectId = issue.projectId {
                byTeamAndProject[issue.teamId, default: [:]][projectId, default: []].append(issue)
            } else {
                unassignedByTeam[issue.teamId, default: []].append(issue)
            }
        }

        // 单遍扫描按 teamId 归桶项目
        var projectsByTeam: [String: [LinearProject]] = [:]
        for project in snapshot.projects {
            for teamId in project.teamIds {
                projectsByTeam[teamId, default: []].append(project)
            }
        }

        return targetTeams.map { team in
            let sortedStates = team.sortedStates
            var stateColors: [String: Color] = Dictionary(minimumCapacity: sortedStates.count)
            for state in sortedStates {
                stateColors[state.id] = Color.fromLinearHex(state.color, fallback: .secondary)
            }

            let projectIssueMap = byTeamAndProject[team.id] ?? [:]
            let teamProjects = (projectsByTeam[team.id] ?? []).filter {
                showAllProjects || projectIssueMap[$0.id] != nil
            }

            var projectSections: [LinearProjectSection] = []
            projectSections.reserveCapacity(teamProjects.count + 1)

            // 1. 未归属项目 / 灵感池（仅存在任务时显示）
            if let rawUnassigned = unassignedByTeam[team.id], !rawUnassigned.isEmpty {
                projectSections.append(
                    LinearProjectSection(
                        id: "unassigned-\(team.id)",
                        teamId: team.id,
                        projectId: nil,
                        title: "未归属项目 / 灵感池",
                        subtitle: "尚未关联到具体 Project 的任务与想法",
                        color: .secondary,
                        progress: nil,
                        url: nil,
                        issues: sortIssues(rawUnassigned)
                    )
                )
            }

            // 2. 项目卡片（有任务的排前面，按字典序次之；每桶仅排序一次）
            let sortedProjects = teamProjects.sorted { lhs, rhs in
                let lHas = !(projectIssueMap[lhs.id]?.isEmpty ?? true)
                let rHas = !(projectIssueMap[rhs.id]?.isEmpty ?? true)
                if lHas != rHas { return lHas }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }

            for project in sortedProjects {
                let rawIssues = projectIssueMap[project.id] ?? []
                let sortedIssues = rawIssues.isEmpty ? [] : sortIssues(rawIssues)
                projectSections.append(
                    LinearProjectSection(
                        id: project.id,
                        teamId: team.id,
                        projectId: project.id,
                        title: project.name,
                        subtitle: project.description,
                        color: Color.fromLinearHex(project.color, fallback: Theme.accent),
                        progress: project.progress,
                        url: project.url,
                        issues: sortedIssues
                    )
                )
            }

            return LinearTeamSection(
                team: team,
                sortedStates: sortedStates,
                stateColors: stateColors,
                projectCount: teamProjects.count,
                issueCount: visibleCountByTeam[team.id] ?? 0,
                projectSections: projectSections
            )
        }
    }

    public static func sortIssues(_ items: [LinearIssue]) -> [LinearIssue] {
        let stateRank: [String: Int] = [
            "started": 0,
            "unstarted": 1,
            "backlog": 2,
            "triage": 3,
            "completed": 4,
            "canceled": 5
        ]
        return items.sorted { lhs, rhs in
            let lRank = stateRank[lhs.state.type] ?? 9
            let rRank = stateRank[rhs.state.type] ?? 9
            if lRank != rRank { return lRank < rRank }

            let lPri = lhs.priority == 0 ? 9 : lhs.priority
            let rPri = rhs.priority == 0 ? 9 : rhs.priority
            if lPri != rPri { return lPri < rPri }

            return lhs.updatedAt > rhs.updatedAt
        }
    }

    // MARK: - 磁盘快照持久化（SWR 毫秒首屏）

    public nonisolated static func saveSnapshotToDisk(
        _ snapshot: LinearWorkspaceSnapshot,
        to url: URL? = nil
    ) {
        let targetURL = url ?? cacheFileURL
        do {
            let dir = targetURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(snapshot)
            try data.write(to: targetURL, options: .atomic)
        } catch {
            // 缓存写失败不影响主流程
        }
    }

    public nonisolated static func loadSnapshotFromDisk(
        from url: URL? = nil
    ) -> LinearWorkspaceSnapshot? {
        let targetURL = url ?? cacheFileURL
        guard let data = try? Data(contentsOf: targetURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(LinearWorkspaceSnapshot.self, from: data)
    }

    private nonisolated static func clearDiskSnapshot() {
        try? FileManager.default.removeItem(at: cacheFileURL)
    }
}
