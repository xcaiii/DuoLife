import Foundation
import SwiftUI

public enum LinearCaptureKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case issue = "issue"
    case project = "project"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .issue: return "任务 (Issue)"
        case .project: return "项目 (Project)"
        }
    }

    public var icon: String {
        switch self {
        case .issue: return "smallcircle.filled.circle"
        case .project: return "folder"
        }
    }
}

public struct LinearViewer: Codable, Equatable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct LinearWorkflowState: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let type: String
    public let color: String
    public let position: Double

    public init(id: String, name: String, type: String, color: String, position: Double) {
        self.id = id
        self.name = name
        self.type = type
        self.color = color
        self.position = position
    }

    public var isCompletedOrCanceled: Bool {
        type == "completed" || type == "canceled"
    }

    public var statusIcon: String {
        switch type {
        case "backlog": return "circle.dotted"
        case "unstarted": return "circle"
        case "started": return "circle.lefthalf.filled"
        case "completed": return "checkmark.circle.fill"
        case "canceled": return "xmark.circle"
        default: return "circle"
        }
    }
}

public struct LinearTeam: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let key: String
    public let description: String?
    public let states: [LinearWorkflowState]

    public init(
        id: String,
        name: String,
        key: String,
        description: String? = nil,
        states: [LinearWorkflowState] = []
    ) {
        self.id = id
        self.name = name
        self.key = key
        self.description = description
        self.states = states
    }

    public var sortedStates: [LinearWorkflowState] {
        let typeOrder: [String: Int] = [
            "triage": 0,
            "backlog": 1,
            "unstarted": 2,
            "started": 3,
            "completed": 4,
            "canceled": 5
        ]
        return states.sorted { lhs, rhs in
            let lOrder = typeOrder[lhs.type] ?? 9
            let rOrder = typeOrder[rhs.type] ?? 9
            if lOrder != rOrder { return lOrder < rOrder }
            return lhs.position < rhs.position
        }
    }
}

public struct LinearProject: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let description: String?
    public let color: String?
    public let state: String
    public let progress: Double
    public let url: String
    public let teamIds: [String]

    public init(
        id: String,
        name: String,
        description: String? = nil,
        color: String? = nil,
        state: String = "backlog",
        progress: Double = 0,
        url: String = "",
        teamIds: [String] = []
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.color = color
        self.state = state
        self.progress = progress
        self.url = url
        self.teamIds = teamIds
    }
}

public struct LinearIssue: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let identifier: String
    public let title: String
    public let description: String?
    public let priority: Int
    public let url: String
    public let updatedAt: String
    public let teamId: String
    public let projectId: String?
    public let state: LinearWorkflowState
    public let assigneeName: String?

    public init(
        id: String,
        identifier: String,
        title: String,
        description: String? = nil,
        priority: Int = 0,
        url: String = "",
        updatedAt: String = "",
        teamId: String,
        projectId: String? = nil,
        state: LinearWorkflowState,
        assigneeName: String? = nil
    ) {
        self.id = id
        self.identifier = identifier
        self.title = title
        self.description = description
        self.priority = priority
        self.url = url
        self.updatedAt = updatedAt
        self.teamId = teamId
        self.projectId = projectId
        self.state = state
        self.assigneeName = assigneeName
    }

    public var priorityLabel: String {
        Self.priorityTitle(for: priority)
    }

    public static func priorityTitle(for level: Int) -> String {
        switch level {
        case 1: return "紧急"
        case 2: return "高"
        case 3: return "中"
        case 4: return "低"
        default: return "无"
        }
    }

    public func withState(_ newState: LinearWorkflowState) -> LinearIssue {
        withAssignment(teamId: teamId, projectId: projectId, state: newState)
    }

    public func withAssignment(
        teamId newTeamId: String,
        projectId newProjectId: String?,
        state newState: LinearWorkflowState
    ) -> LinearIssue {
        LinearIssue(
            id: id,
            identifier: identifier,
            title: title,
            description: description,
            priority: priority,
            url: url,
            updatedAt: updatedAt,
            teamId: newTeamId,
            projectId: newProjectId,
            state: newState,
            assigneeName: assigneeName
        )
    }
}

public struct LinearWorkspaceSnapshot: Codable, Equatable, Sendable {
    public let viewer: LinearViewer
    public let teams: [LinearTeam]
    public let projects: [LinearProject]
    public let issues: [LinearIssue]
    public let fetchedAt: Date
    public let teamsSyncedAt: Date

    public init(
        viewer: LinearViewer,
        teams: [LinearTeam],
        projects: [LinearProject],
        issues: [LinearIssue],
        fetchedAt: Date = Date(),
        teamsSyncedAt: Date? = nil
    ) {
        self.viewer = viewer
        self.teams = teams
        self.projects = projects
        self.issues = issues
        self.fetchedAt = fetchedAt
        self.teamsSyncedAt = teamsSyncedAt ?? fetchedAt
    }

    private enum CodingKeys: String, CodingKey {
        case viewer, teams, projects, issues, fetchedAt, teamsSyncedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.viewer = try container.decode(LinearViewer.self, forKey: .viewer)
        self.teams = try container.decode([LinearTeam].self, forKey: .teams)
        self.projects = try container.decode([LinearProject].self, forKey: .projects)
        self.issues = try container.decode([LinearIssue].self, forKey: .issues)
        let fetched = try container.decode(Date.self, forKey: .fetchedAt)
        self.fetchedAt = fetched
        self.teamsSyncedAt = try container.decodeIfPresent(Date.self, forKey: .teamsSyncedAt) ?? fetched
    }

    /// 合并增量同步返回的 projects 与变更 issues（保留不变的 viewer / teams / states）
    public func mergingDelta(
        projects updatedProjects: [LinearProject],
        updatedIssues: [LinearIssue],
        syncedAt: Date = Date()
    ) -> LinearWorkspaceSnapshot {
        var issueById = Dictionary(uniqueKeysWithValues: issues.map { ($0.id, $0) })
        for issue in updatedIssues {
            issueById[issue.id] = issue
        }
        return LinearWorkspaceSnapshot(
            viewer: viewer,
            teams: teams,
            projects: updatedProjects,
            issues: Array(issueById.values),
            fetchedAt: syncedAt,
            teamsSyncedAt: teamsSyncedAt
        )
    }
}

// MARK: - 预计算只读视图投影（View 渲染层零 filter / 零 sort / 零 hex 解析）

public struct LinearProjectSection: Identifiable, Equatable, Sendable {
    public let id: String
    public let teamId: String
    public let projectId: String?
    public let title: String
    public let subtitle: String?
    public let color: Color
    public let progress: Double?
    public let url: String?
    public let issues: [LinearIssue]

    public init(
        id: String,
        teamId: String,
        projectId: String?,
        title: String,
        subtitle: String?,
        color: Color,
        progress: Double?,
        url: String?,
        issues: [LinearIssue]
    ) {
        self.id = id
        self.teamId = teamId
        self.projectId = projectId
        self.title = title
        self.subtitle = subtitle
        self.color = color
        self.progress = progress
        self.url = url
        self.issues = issues
    }
}

public struct LinearTeamSection: Identifiable, Equatable, Sendable {
    public let id: String
    public let team: LinearTeam
    public let sortedStates: [LinearWorkflowState]
    public let stateColors: [String: Color]
    public let projectCount: Int
    public let issueCount: Int
    public let projectSections: [LinearProjectSection]

    public init(
        team: LinearTeam,
        sortedStates: [LinearWorkflowState],
        stateColors: [String: Color],
        projectCount: Int,
        issueCount: Int,
        projectSections: [LinearProjectSection]
    ) {
        self.id = team.id
        self.team = team
        self.sortedStates = sortedStates
        self.stateColors = stateColors
        self.projectCount = projectCount
        self.issueCount = issueCount
        self.projectSections = projectSections
    }
}

/// 顶部 AI 回车直投时的乐观后台占位条目
public struct LinearPendingCapture: Identifiable, Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case processingAI
        case submittingLinear(title: String)
        case failed(String)
    }

    public let id: UUID
    public let rawText: String
    public var phase: Phase
    public var draft: LinearAICaptureDraft?
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        rawText: String,
        phase: Phase = .processingAI,
        draft: LinearAICaptureDraft? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.rawText = rawText
        self.phase = phase
        self.draft = draft
        self.createdAt = createdAt
    }
}

public struct LinearAICaptureDraft: Equatable, Sendable {
    public var kind: LinearCaptureKind
    public var teamId: String
    public var projectId: String?
    public var stateId: String?
    public var priority: Int
    public var title: String
    public var description: String
    public var reasoning: String?

    public init(
        kind: LinearCaptureKind,
        teamId: String,
        projectId: String? = nil,
        stateId: String? = nil,
        priority: Int = 0,
        title: String = "",
        description: String = "",
        reasoning: String? = nil
    ) {
        self.kind = kind
        self.teamId = teamId
        self.projectId = projectId
        self.stateId = stateId
        self.priority = priority
        self.title = title
        self.description = description
        self.reasoning = reasoning
    }
}

public struct MagpieModelOption: Identifiable, Equatable, Sendable {
    public let id: String
    public let displayName: String

    public init(id: String, displayName: String) {
        self.id = id
        self.displayName = displayName
    }

    public var isRoutingGroup: Bool {
        id.hasPrefix("group/") || id.hasPrefix("auto/")
    }
}

public extension Color {
    /// 解析 Linear 返回的 Hex 颜色（例如 "#5e6ad2"），无效时回退至默认主题色
    static func fromLinearHex(_ hex: String?, fallback: Color = Theme.accent) -> Color {
        guard let hex else { return fallback }
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else {
            return fallback
        }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}
