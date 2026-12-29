import SwiftUI
import AppKit

/// Linear 主画布视图：隔离式顶部 AI 零阻塞录入条 + 预计算只读投影分组列表
public struct LinearWorkspaceView: View {
    @Environment(LinearDataManager.self) private var linearManager

    @Binding var showingSettings: Bool

    @State private var captureRequest: LinearCaptureRequest?
    @State private var expandedProjectIds: Set<String> = []
    @State private var collapsedProjectIds: Set<String> = []
    @State private var expandedIssueIds: Set<String> = []
    @State private var hoveredDropTargetId: String? = nil

    public init(showingSettings: Binding<Bool>) {
        self._showingSettings = showingSettings
    }

    public var body: some View {
        Group {
            if !linearManager.hasAPIKey && linearManager.snapshot == nil {
                onboardingEmptyState
            } else {
                VStack(spacing: 0) {
                    // 独立子视图隔离 @State 输入态：打字时下方列表 0 次重算
                    LinearQuickCaptureBar(
                        onQuickSubmit: { text in
                            linearManager.enqueueAICapture(rawText: text)
                        },
                        onOpenManual: { text in
                            captureRequest = LinearCaptureRequest(
                                prompt: text,
                                preferredKind: nil,
                                teamId: linearManager.selectedTeamId,
                                projectId: nil,
                                autoGenerate: false
                            )
                        }
                    )
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                    .padding(.bottom, 10)

                    if !linearManager.pendingCaptures.isEmpty {
                        pendingCapturesStack
                            .padding(.horizontal, 18)
                            .padding(.bottom, 8)
                    }

                    if let result = linearManager.lastSubmitResult {
                        submitFeedbackBanner(result)
                            .padding(.horizontal, 18)
                            .padding(.bottom, 8)
                    }

                    if let errorMessage = linearManager.errorMessage {
                        errorBanner(errorMessage)
                            .padding(.horizontal, 18)
                            .padding(.bottom, 8)
                    }

                    Divider()

                    if linearManager.isLoading && linearManager.displaySections.isEmpty {
                        VStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.regular)
                            Text("正在从 Linear 同步项目与任务...")
                                .font(.system(size: 12.5, design: .rounded))
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if linearManager.displaySections.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "tray")
                                .font(.system(size: 28))
                                .foregroundColor(.secondary.opacity(0.6))
                            Text("暂无可显示的 Linear 团队或任务")
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundColor(.secondary)
                            Button("重新同步") {
                                Task { await linearManager.refresh(forceFull: true) }
                            }
                            .buttonStyle(.bordered)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 18) {
                                ForEach(linearManager.displaySections) { section in
                                    teamSectionView(section)
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 14)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.calendarCanvasBackground)
        .task {
            await linearManager.refreshIfNeeded()
        }
        .sheet(item: $captureRequest) { request in
            LinearCaptureSheet(
                initialPrompt: request.prompt,
                preferredKind: request.preferredKind,
                teamId: request.teamId,
                projectId: request.projectId,
                autoGenerate: request.autoGenerate
            )
            .environment(linearManager)
        }
    }

    // MARK: - 未配置 API Key 引导页

    private var onboardingEmptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 38))
                .foregroundColor(Theme.purple.opacity(0.85))

            VStack(spacing: 6) {
                Text("连接你的 Linear 工作区")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Text("查看各项目下的任务进度，并用本机 Magpie AI 将大白话回车直存 Linear")
                    .font(.system(size: 12.5, design: .rounded))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 400)
            }

            Button(action: { showingSettings = true }) {
                HStack(spacing: 6) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 11.5))
                    Text("填写 Linear Personal API Key")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Theme.accent)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 后台 AI 直投队列条

    private var pendingCapturesStack: some View {
        VStack(spacing: 6) {
            ForEach(linearManager.pendingCaptures) { item in
                pendingCaptureRow(item)
            }
        }
    }

    private func pendingCaptureRow(_ item: LinearPendingCapture) -> some View {
        HStack(spacing: 8) {
            switch item.phase {
            case .processingAI:
                ProgressView()
                    .controlSize(.small)
                Text("AI 整理中：")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundColor(Theme.purple)
                Text(item.rawText)
                    .font(.system(size: 11.5, design: .rounded))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer()

            case .submittingLinear(let title):
                ProgressView()
                    .controlSize(.small)
                Text("正在写入 Linear：")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundColor(Theme.accent)
                Text(title)
                    .font(.system(size: 11.5, design: .rounded))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Spacer()

            case .failed(let message):
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.rose)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.rawText)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .lineLimit(1)
                    Text(message)
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundColor(Theme.rose)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Button("重试") {
                    linearManager.retryPendingCapture(id: item.id)
                }
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundColor(Theme.accent)
                .buttonStyle(.plain)

                Button("手动") {
                    let prompt = item.draft?.title ?? item.rawText
                    linearManager.dismissPendingCapture(id: item.id)
                    captureRequest = LinearCaptureRequest(
                        prompt: prompt,
                        preferredKind: item.draft?.kind,
                        teamId: item.draft?.teamId ?? linearManager.selectedTeamId,
                        projectId: item.draft?.projectId,
                        autoGenerate: false
                    )
                }
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundColor(.secondary)
                .buttonStyle(.plain)

                Button(action: { linearManager.dismissPendingCapture(id: item.id) }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(pendingRowBackground(item.phase))
        .cornerRadius(8)
    }

    private func pendingRowBackground(_ phase: LinearPendingCapture.Phase) -> Color {
        switch phase {
        case .processingAI: return Theme.purple.opacity(0.08)
        case .submittingLinear: return Theme.accent.opacity(0.08)
        case .failed: return Theme.rose.opacity(0.09)
        }
    }

    // MARK: - 提示横幅

    private func submitFeedbackBanner(_ result: LinearSubmitResult) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(Theme.emerald)
            Text(result.kind == .issue ? "已保存任务" : "已创建项目")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            if let identifier = result.identifier {
                Text(identifier)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(Theme.accent)
            }
            Text(result.title)
                .font(.system(size: 11.5, design: .rounded))
                .lineLimit(1)
            Spacer()
            if let url = URL(string: result.url), !result.url.isEmpty {
                Button("在 Linear 打开") {
                    NSWorkspace.shared.open(url)
                }
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundColor(Theme.accent)
                .buttonStyle(.plain)
            }
            Button(action: { linearManager.lastSubmitResult = nil }) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Theme.emerald.opacity(0.1))
        .cornerRadius(8)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(Theme.rose)
            Text(message)
                .font(.system(size: 11.5, design: .rounded))
                .foregroundColor(Theme.rose)
                .lineLimit(2)
            Spacer()
            Button("配置") {
                showingSettings = true
            }
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundColor(Theme.accent)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Theme.rose.opacity(0.09))
        .cornerRadius(8)
    }

    // MARK: - Team 与 Project 零计算投影渲染

    private func teamSectionView(_ section: LinearTeamSection) -> some View {
        let team = section.team
        let teamDropId = "team-pool-\(team.id)"
        let isTeamTargeted = hoveredDropTargetId == teamDropId

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(team.key)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(team.key == "TRD" ? Theme.amber : Theme.accent)
                    .cornerRadius(5)

                Text(team.name)
                    .font(.system(size: 14, weight: .bold, design: .rounded))

                Text("\(section.projectCount) 项目 · \(section.issueCount) 任务")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundColor(.secondary)

                Spacer()

                if isTeamTargeted {
                    Text("松开移入 \(team.name) 灵感池")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundColor(Theme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Theme.accent.opacity(0.12))
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isTeamTargeted ? Theme.accent.opacity(0.08) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(isTeamTargeted ? Theme.accent.opacity(0.65) : Color.clear, lineWidth: 1.5)
            )
            .dropDestination(for: String.self) { droppedPayloads, _ in
                handleIssueDrop(
                    payloads: droppedPayloads,
                    targetCardKey: "unassigned-\(team.id)",
                    targetTeamId: team.id,
                    targetProjectId: nil
                )
            } isTargeted: { targeted in
                updateDropHighlight(targetId: teamDropId, targeted: targeted)
            }

            ForEach(section.projectSections) { projectSection in
                projectCard(projectSection, teamSection: section)
            }
        }
    }

    private func isProjectExpanded(cardKey: String, hasIssues: Bool) -> Bool {
        if expandedProjectIds.contains(cardKey) { return true }
        if collapsedProjectIds.contains(cardKey) { return false }
        return hasIssues
    }

    private func toggleProjectExpanded(cardKey: String, currentlyExpanded: Bool) {
        if currentlyExpanded {
            expandedProjectIds.remove(cardKey)
            collapsedProjectIds.insert(cardKey)
        } else {
            collapsedProjectIds.remove(cardKey)
            expandedProjectIds.insert(cardKey)
        }
    }

    private func projectCard(
        _ projectSection: LinearProjectSection,
        teamSection: LinearTeamSection
    ) -> some View {
        let issues = projectSection.issues
        let isExpanded = isProjectExpanded(cardKey: projectSection.id, hasIssues: !issues.isEmpty)
        let color = projectSection.color
        let isDropTargeted = hoveredDropTargetId == projectSection.id

        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        toggleProjectExpanded(cardKey: projectSection.id, currentlyExpanded: isExpanded)
                    }
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.secondary)
                            .frame(width: 12)

                        Circle()
                            .fill(color)
                            .frame(width: 8, height: 8)

                        Text(projectSection.title)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(.primary)

                        Text("\(issues.count)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(issues.isEmpty ? .secondary : color)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background((issues.isEmpty ? Color.secondary : color).opacity(0.12))
                            .clipShape(Capsule())

                        if isDropTargeted {
                            Text(projectSection.projectId == nil ? "松开移入灵感池" : "松开移入此项目")
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundColor(color)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 1.5)
                                .background(color.opacity(0.14))
                                .clipShape(Capsule())
                        } else if let subtitle = projectSection.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 11, design: .rounded))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if let progress = projectSection.progress, progress > 0 {
                    HStack(spacing: 4) {
                        ProgressView(value: min(max(progress, 0), 1))
                            .frame(width: 44)
                            .tint(color)
                        Text("\(Int((progress * 100).rounded()))%")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary)
                            .frame(width: 30, alignment: .trailing)
                    }
                }

                Button(action: {
                    captureRequest = LinearCaptureRequest(
                        prompt: "",
                        preferredKind: .issue,
                        teamId: projectSection.teamId,
                        projectId: projectSection.projectId,
                        autoGenerate: false
                    )
                }) {
                    Image(systemName: "plus")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.04))
                        .cornerRadius(5)
                }
                .buttonStyle(.plain)
                .help("往此项目下手动添加任务")

                if let url = projectSection.url, let parsedURL = URL(string: url), !url.isEmpty {
                    Button(action: { NSWorkspace.shared.open(parsedURL) }) {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.secondary)
                            .frame(width: 22, height: 22)
                            .background(Color.primary.opacity(0.04))
                            .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .help("在 Linear 中打开项目")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            if isExpanded {
                Divider()
                    .padding(.horizontal, 12)

                if issues.isEmpty {
                    HStack {
                        Text(linearManager.showCompletedIssues ? "该项目下暂无任务" : "暂无进行中或待办任务")
                            .font(.system(size: 11.5, design: .rounded))
                            .foregroundColor(.secondary.opacity(0.8))
                        Spacer()
                    }
                    .padding(.horizontal, 32)
                    .padding(.vertical, 10)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(issues.enumerated()), id: \.element.id) { idx, issue in
                            issueRow(issue, teamSection: teamSection)
                            if idx < issues.count - 1 {
                                Divider()
                                    .padding(.leading, 34)
                                    .padding(.trailing, 12)
                            }
                        }
                    }
                }
            }
        }
        .background(isDropTargeted ? color.opacity(0.08) : Theme.cardBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(isDropTargeted ? color.opacity(0.75) : Theme.cardBorder, lineWidth: isDropTargeted ? 1.5 : 1)
        )
        .cornerRadius(10)
        .dropDestination(for: String.self) { droppedPayloads, _ in
            handleIssueDrop(
                payloads: droppedPayloads,
                targetCardKey: projectSection.id,
                targetTeamId: projectSection.teamId,
                targetProjectId: projectSection.projectId
            )
        } isTargeted: { targeted in
            updateDropHighlight(targetId: projectSection.id, targeted: targeted)
        }
    }

    private func handleIssueDrop(
        payloads: [String],
        targetCardKey: String,
        targetTeamId: String,
        targetProjectId: String?
    ) -> Bool {
        guard let payload = payloads.first,
              let issueId = LinearDataManager.decodeIssueDragPayload(payload) else {
            return false
        }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
            collapsedProjectIds.remove(targetCardKey)
            expandedProjectIds.insert(targetCardKey)
            hoveredDropTargetId = nil
        }
        Task {
            await linearManager.moveIssue(
                issueId: issueId,
                toTeamId: targetTeamId,
                projectId: targetProjectId
            )
        }
        return true
    }

    private func updateDropHighlight(targetId: String, targeted: Bool) {
        withAnimation(.easeInOut(duration: 0.12)) {
            if targeted {
                hoveredDropTargetId = targetId
            } else if hoveredDropTargetId == targetId {
                hoveredDropTargetId = nil
            }
        }
    }

    private func issueRow(_ issue: LinearIssue, teamSection: LinearTeamSection) -> some View {
        let isExpanded = expandedIssueIds.contains(issue.id)
        let stateColor = teamSection.stateColors[issue.state.id] ?? .secondary

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(teamSection.sortedStates) { state in
                        Button(action: {
                            Task { await linearManager.updateIssueState(issue: issue, to: state) }
                        }) {
                            HStack {
                                Image(systemName: state.statusIcon)
                                Text(state.name)
                                if state.id == issue.state.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: issue.state.statusIcon)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(stateColor)
                        .frame(width: 18, height: 18)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("状态：\(issue.state.name)（点击瞬切）")

                // 用 onTapGesture 替代内层 Button，避免拦截父级 .draggable 导致整行无法拖动
                HStack(spacing: 8) {
                    Text(issue.identifier)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(.secondary)
                        .frame(minWidth: 52, alignment: .leading)

                    Text(issue.title)
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundColor(issue.state.isCompletedOrCanceled ? .secondary : .primary)
                        .strikethrough(issue.state.isCompletedOrCanceled)
                        .lineLimit(isExpanded ? nil : 1)

                    Spacer(minLength: 6)

                    if issue.priority >= 1 && issue.priority <= 3 {
                        Text(issue.priorityLabel)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundColor(priorityColor(issue.priority))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(priorityColor(issue.priority).opacity(0.12))
                            .clipShape(Capsule())
                    }

                    Text(issue.state.name)
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundColor(stateColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(stateColor.opacity(0.11))
                        .clipShape(Capsule())
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        if isExpanded {
                            expandedIssueIds.remove(issue.id)
                        } else {
                            expandedIssueIds.insert(issue.id)
                        }
                    }
                }

                if let parsedURL = URL(string: issue.url), !issue.url.isEmpty {
                    Button(action: { NSWorkspace.shared.open(parsedURL) }) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary.opacity(0.75))
                    }
                    .buttonStyle(.plain)
                    .help("在 Linear 中打开 \(issue.identifier)")
                }
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    if let desc = issue.description?.trimmingCharacters(in: .whitespacesAndNewlines), !desc.isEmpty {
                        Text(desc)
                            .font(.system(size: 11.5, design: .rounded))
                            .foregroundColor(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(9)
                            .background(Theme.innerBackground)
                            .cornerRadius(7)
                    } else {
                        Text("暂无详细描述")
                            .font(.system(size: 11, design: .rounded))
                            .foregroundColor(.secondary.opacity(0.7))
                    }
                }
                .padding(.leading, 26)
                .padding(.trailing, 8)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .draggable(LinearDataManager.encodeIssueDragPayload(issue.id)) {
            HStack(spacing: 6) {
                Image(systemName: issue.state.statusIcon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(stateColor)
                Text(issue.identifier)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(.secondary)
                Text(issue.title)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.cardBackground)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Theme.accent.opacity(0.45), lineWidth: 1)
            )
            .cornerRadius(8)
        }
        .contextMenu {
            Menu("移动到项目") {
                ForEach(linearManager.teams) { team in
                    let teamProjects = linearManager.projects(for: team.id)
                    Section(header: Text("\(team.name) (\(team.key))")) {
                        Button(action: {
                            Task {
                                await linearManager.moveIssue(
                                    issueId: issue.id,
                                    toTeamId: team.id,
                                    projectId: nil
                                )
                            }
                        }) {
                            HStack {
                                Text("无项目（灵感池）")
                                if issue.teamId == team.id && issue.projectId == nil {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }

                        ForEach(teamProjects) { project in
                            Button(action: {
                                Task {
                                    await linearManager.moveIssue(
                                        issueId: issue.id,
                                        toTeamId: team.id,
                                        projectId: project.id
                                    )
                                }
                            }) {
                                HStack {
                                    Text(project.name)
                                    if issue.teamId == team.id && issue.projectId == project.id {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                }
            }

            if let parsedURL = URL(string: issue.url), !issue.url.isEmpty {
                Divider()
                Button("在 Linear 中打开") {
                    NSWorkspace.shared.open(parsedURL)
                }
            }
        }
    }

    private func priorityColor(_ priority: Int) -> Color {
        switch priority {
        case 1: return Theme.rose
        case 2: return Theme.amber
        case 3: return Theme.accent
        default: return .secondary
        }
    }
}

// MARK: - 独立隔离的顶部 AI 零阻塞录入条（击键零扩散至下方任务列表）

private struct LinearQuickCaptureBar: View {
    let onQuickSubmit: (String) -> Void
    let onOpenManual: (String) -> Void

    @State private var quickPrompt: String = ""

    private var hasText: Bool {
        !quickPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.purple)
                .padding(.leading, 4)

            TextField(
                "用大白话记个想法、任务或新项目，直接回车由 AI 后台整理并存入 Linear...",
                text: $quickPrompt
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13, design: .rounded))
            .onSubmit {
                submitImmediately()
            }

            Button(action: submitImmediately) {
                HStack(spacing: 4) {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text("AI 直存")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 11)
                .frame(height: 26)
                .background(hasText ? Theme.purple : Theme.purple.opacity(0.4))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!hasText)
            .help("直接回车后台 AI 整理并保存至 Linear（无需弹窗等待）")

            Button(action: {
                let text = quickPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                onOpenManual(text)
            }) {
                Text("手动")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 9)
                    .frame(height: 26)
                    .background(Color.primary.opacity(0.05))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("手动填写或先预览调整后再写入 Linear")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Theme.innerBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Theme.purple.opacity(0.28), lineWidth: 1)
        )
        .cornerRadius(11)
        .shadow(color: Color.black.opacity(0.03), radius: 4, y: 1.5)
    }

    private func submitImmediately() {
        let trimmed = quickPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        quickPrompt = ""
        onQuickSubmit(trimmed)
    }
}

private struct LinearCaptureRequest: Identifiable {
    let id = UUID()
    let prompt: String
    let preferredKind: LinearCaptureKind?
    let teamId: String?
    let projectId: String?
    let autoGenerate: Bool
}
