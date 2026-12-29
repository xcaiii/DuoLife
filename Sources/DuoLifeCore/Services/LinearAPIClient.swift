import Foundation

public enum LinearAPIError: LocalizedError {
    case missingAPIKey
    case invalidResponse
    case httpError(Int, String)
    case graphQLError(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "尚未配置 Linear Personal API Key"
        case .invalidResponse:
            return "Linear 返回了无法解析的响应"
        case .httpError(let code, let detail):
            if code == 401 {
                return "Linear API Key 无效或已过期 (HTTP 401)"
            }
            return "Linear 请求失败 (HTTP \(code)): \(detail)"
        case .graphQLError(let message):
            return "Linear 接口报错：\(message)"
        }
    }
}

/// 轻量级 Linear GraphQL 客户端（持久连接复用 + 单次全量/增量同步）
public struct LinearAPIClient: Sendable {
    public static let endpoint = URL(string: "https://api.linear.app/graphql")!

    private static let sharedSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 25
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config)
    }()

    private static let decoder = JSONDecoder()

    private let session: URLSession

    public init(session: URLSession? = nil) {
        self.session = session ?? Self.sharedSession
    }

    // MARK: - 单次全量拉取（Viewer + Teams + States + Projects + 最近 200 条 Issues，内存过滤含已完成）

    public func fetchWorkspace(apiKey: String) async throws -> LinearWorkspaceSnapshot {
        let response: GraphQLResponse<WorkspaceData> = try await execute(
            apiKey: apiKey,
            query: Self.workspaceFullQuery,
            variables: nil
        )
        guard let data = response.data else {
            throw LinearAPIError.invalidResponse
        }

        let now = Date()
        let viewer = LinearViewer(id: data.viewer.id, name: data.viewer.name)
        let teams = data.teams.nodes.map { node in
            LinearTeam(
                id: node.id,
                name: node.name,
                key: node.key,
                description: node.description,
                states: node.states.nodes.map { st in
                    LinearWorkflowState(
                        id: st.id,
                        name: st.name,
                        type: st.type,
                        color: st.color,
                        position: st.position
                    )
                }
            )
        }

        let projects = data.projects.nodes.map { $0.toModel() }
        let issues = data.issues.nodes.map { $0.toModel() }

        return LinearWorkspaceSnapshot(
            viewer: viewer,
            teams: teams,
            projects: projects,
            issues: issues,
            fetchedAt: now,
            teamsSyncedAt: now
        )
    }

    // MARK: - 增量拉取（跳过不变的 viewer/teams/states，仅同步 projects 与变更 issues）

    public func fetchDelta(
        apiKey: String,
        updatedSinceISO8601: String
    ) async throws -> (projects: [LinearProject], issues: [LinearIssue]) {
        let response: GraphQLResponse<DeltaData> = try await execute(
            apiKey: apiKey,
            query: Self.workspaceDeltaQuery,
            variables: ["since": updatedSinceISO8601]
        )
        guard let data = response.data else {
            throw LinearAPIError.invalidResponse
        }
        return (
            projects: data.projects.nodes.map { $0.toModel() },
            issues: data.issues.nodes.map { $0.toModel() }
        )
    }

    // MARK: - 创建 Issue

    public func createIssue(
        apiKey: String,
        teamId: String,
        title: String,
        description: String?,
        projectId: String?,
        stateId: String?,
        priority: Int,
        assigneeId: String?
    ) async throws -> LinearIssue {
        var input: [String: Any] = [
            "teamId": teamId,
            "title": title,
            "priority": max(0, min(4, priority))
        ]
        if let desc = description?.trimmingCharacters(in: .whitespacesAndNewlines), !desc.isEmpty {
            input["description"] = desc
        }
        if let projectId, !projectId.isEmpty {
            input["projectId"] = projectId
        }
        if let stateId, !stateId.isEmpty {
            input["stateId"] = stateId
        }
        if let assigneeId, !assigneeId.isEmpty {
            input["assigneeId"] = assigneeId
        }

        let response: GraphQLResponse<IssueCreateData> = try await execute(
            apiKey: apiKey,
            query: Self.issueCreateMutation,
            variables: ["input": input]
        )
        guard let payload = response.data?.issueCreate, payload.success, let issue = payload.issue else {
            throw LinearAPIError.graphQLError("创建任务失败，未返回新建对象")
        }
        return issue.toModel()
    }

    // MARK: - 创建 Project

    public func createProject(
        apiKey: String,
        name: String,
        description: String?,
        teamIds: [String],
        leadId: String?,
        priority: Int
    ) async throws -> LinearProject {
        var input: [String: Any] = [
            "name": name,
            "teamIds": teamIds,
            "priority": max(0, min(4, priority))
        ]
        if let desc = description?.trimmingCharacters(in: .whitespacesAndNewlines), !desc.isEmpty {
            input["description"] = desc
        }
        if let leadId, !leadId.isEmpty {
            input["leadId"] = leadId
        }

        let response: GraphQLResponse<ProjectCreateData> = try await execute(
            apiKey: apiKey,
            query: Self.projectCreateMutation,
            variables: ["input": input]
        )
        guard let payload = response.data?.projectCreate, payload.success, let project = payload.project else {
            throw LinearAPIError.graphQLError("创建项目失败，未返回新建对象")
        }
        return project.toModel()
    }

    // MARK: - 更新 Issue 状态

    public func updateIssueState(
        apiKey: String,
        issueId: String,
        stateId: String
    ) async throws -> LinearIssue {
        let response: GraphQLResponse<IssueUpdateData> = try await execute(
            apiKey: apiKey,
            query: Self.issueUpdateMutation,
            variables: [
                "id": issueId,
                "input": ["stateId": stateId]
            ]
        )
        guard let payload = response.data?.issueUpdate, payload.success, let issue = payload.issue else {
            throw LinearAPIError.graphQLError("更新任务状态失败")
        }
        return issue.toModel()
    }

    // MARK: - 更新 Issue 归属项目 / 团队（projectId 传 nil 时显式置 null 移入灵感池）

    public func updateIssueAssignment(
        apiKey: String,
        issueId: String,
        teamId: String?,
        projectId: String?,
        stateId: String?
    ) async throws -> LinearIssue {
        var input: [String: Any] = [
            "projectId": projectId ?? NSNull()
        ]
        if let teamId, !teamId.isEmpty {
            input["teamId"] = teamId
        }
        if let stateId, !stateId.isEmpty {
            input["stateId"] = stateId
        }

        let response: GraphQLResponse<IssueUpdateData> = try await execute(
            apiKey: apiKey,
            query: Self.issueUpdateMutation,
            variables: [
                "id": issueId,
                "input": input
            ]
        )
        guard let payload = response.data?.issueUpdate, payload.success, let issue = payload.issue else {
            throw LinearAPIError.graphQLError("修改任务归属项目失败")
        }
        return issue.toModel()
    }

    // MARK: - 通用 GraphQL 请求

    private func execute<T: Decodable>(
        apiKey: String,
        query: String,
        variables: [String: Any]?
    ) async throws -> GraphQLResponse<T> {
        let cleanedKey = LinearKeychainStore.normalizeAPIKey(apiKey)
        guard !cleanedKey.isEmpty else {
            throw LinearAPIError.missingAPIKey
        }

        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(cleanedKey, forHTTPHeaderField: "Authorization")

        var body: [String: Any] = ["query": query]
        if let variables {
            body["variables"] = variables
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, rawResponse) = try await session.data(for: request)
        guard let http = rawResponse as? HTTPURLResponse else {
            throw LinearAPIError.invalidResponse
        }

        if !(200...299).contains(http.statusCode) {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw LinearAPIError.httpError(http.statusCode, String(text.prefix(240)))
        }

        let decoded = try Self.decoder.decode(GraphQLResponse<T>.self, from: data)
        if let firstError = decoded.errors?.first {
            throw LinearAPIError.graphQLError(firstError.message)
        }
        return decoded
    }

    // MARK: - GraphQL Queries & Mutations

    private static let issueFieldsFragment = """
    id
    identifier
    title
    description
    priority
    url
    updatedAt
    team { id }
    project { id }
    state { id name type color position }
    assignee { name }
    """

    private static let projectFieldsFragment = """
    id
    name
    description
    color
    state
    progress
    url
    teams(first: 20) {
      nodes { id }
    }
    """

    private static let workspaceFullQuery = """
    query DuoLifeWorkspaceFull {
      viewer { id name }
      teams(first: 50) {
        nodes {
          id
          name
          key
          description
          states(first: 50) {
            nodes { id name type color position }
          }
        }
      }
      projects(first: 100) {
        nodes {
          \(projectFieldsFragment)
        }
      }
      issues(first: 200, orderBy: updatedAt) {
        nodes {
          \(issueFieldsFragment)
        }
      }
    }
    """

    private static let workspaceDeltaQuery = """
    query DuoLifeWorkspaceDelta($since: DateTimeOrDuration!) {
      projects(first: 100) {
        nodes {
          \(projectFieldsFragment)
        }
      }
      issues(
        first: 100
        orderBy: updatedAt
        filter: { updatedAt: { gte: $since } }
      ) {
        nodes {
          \(issueFieldsFragment)
        }
      }
    }
    """

    private static let issueCreateMutation = """
    mutation DuoLifeCreateIssue($input: IssueCreateInput!) {
      issueCreate(input: $input) {
        success
        issue {
          \(issueFieldsFragment)
        }
      }
    }
    """

    private static let projectCreateMutation = """
    mutation DuoLifeCreateProject($input: ProjectCreateInput!) {
      projectCreate(input: $input) {
        success
        project {
          \(projectFieldsFragment)
        }
      }
    }
    """

    private static let issueUpdateMutation = """
    mutation DuoLifeUpdateIssue($id: String!, $input: IssueUpdateInput!) {
      issueUpdate(id: $id, input: $input) {
        success
        issue {
          \(issueFieldsFragment)
        }
      }
    }
    """
}

// MARK: - GraphQL DTOs

private struct GraphQLResponse<T: Decodable>: Decodable {
    let data: T?
    let errors: [GraphQLErrorItem]?
}

private struct GraphQLErrorItem: Decodable {
    let message: String
}

private struct NodeList<T: Decodable>: Decodable {
    let nodes: [T]
}

private struct IDRef: Decodable {
    let id: String
}

private struct NameRef: Decodable {
    let name: String
}

private struct ViewerDTO: Decodable {
    let id: String
    let name: String
}

private struct StateDTO: Decodable {
    let id: String
    let name: String
    let type: String
    let color: String
    let position: Double
}

private struct TeamDTO: Decodable {
    let id: String
    let name: String
    let key: String
    let description: String?
    let states: NodeList<StateDTO>
}

private struct ProjectDTO: Decodable {
    let id: String
    let name: String
    let description: String?
    let color: String?
    let state: String
    let progress: Double?
    let url: String
    let teams: NodeList<IDRef>

    func toModel() -> LinearProject {
        LinearProject(
            id: id,
            name: name,
            description: description,
            color: color,
            state: state,
            progress: progress ?? 0,
            url: url,
            teamIds: teams.nodes.map(\.id)
        )
    }
}

private struct IssueDTO: Decodable {
    let id: String
    let identifier: String
    let title: String
    let description: String?
    let priority: Int
    let url: String
    let updatedAt: String
    let team: IDRef
    let project: IDRef?
    let state: StateDTO
    let assignee: NameRef?

    func toModel() -> LinearIssue {
        LinearIssue(
            id: id,
            identifier: identifier,
            title: title,
            description: description,
            priority: priority,
            url: url,
            updatedAt: updatedAt,
            teamId: team.id,
            projectId: project?.id,
            state: LinearWorkflowState(
                id: state.id,
                name: state.name,
                type: state.type,
                color: state.color,
                position: state.position
            ),
            assigneeName: assignee?.name
        )
    }
}

private struct WorkspaceData: Decodable {
    let viewer: ViewerDTO
    let teams: NodeList<TeamDTO>
    let projects: NodeList<ProjectDTO>
    let issues: NodeList<IssueDTO>
}

private struct DeltaData: Decodable {
    let projects: NodeList<ProjectDTO>
    let issues: NodeList<IssueDTO>
}

private struct IssueCreatePayload: Decodable {
    let success: Bool
    let issue: IssueDTO?
}

private struct IssueCreateData: Decodable {
    let issueCreate: IssueCreatePayload
}

private struct ProjectCreatePayload: Decodable {
    let success: Bool
    let project: ProjectDTO?
}

private struct ProjectCreateData: Decodable {
    let projectCreate: ProjectCreatePayload
}

private struct IssueUpdatePayload: Decodable {
    let success: Bool
    let issue: IssueDTO?
}

private struct IssueUpdateData: Decodable {
    let issueUpdate: IssueUpdatePayload
}
