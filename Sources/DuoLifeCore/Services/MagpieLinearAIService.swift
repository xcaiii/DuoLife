import Foundation

public enum MagpieAIError: LocalizedError {
    case invalidBaseURL(String)
    case emptyInput
    case connectionFailed(String)
    case httpError(Int, String)
    case emptyModelResponse
    case invalidJSONOutput(String)

    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL(let url):
            return "Magpie 地址无效：\(url)"
        case .emptyInput:
            return "请先输入你想记录的内容"
        case .connectionFailed(let detail):
            return "无法连接本机 Magpie（请确认 Magpie 已启动）：\(detail)"
        case .httpError(let code, let detail):
            return "Magpie 接口返回异常 (HTTP \(code))：\(detail)"
        case .emptyModelResponse:
            return "模型未返回有效文本内容"
        case .invalidJSONOutput(let detail):
            return "无法解析模型返回的 JSON：\(detail)"
        }
    }
}

/// 通过本机 Magpie OpenAI 兼容端口进行单轮 LLM 结构化加工（保持长连接复用，思考深度交由 Magpie 路由组控制）
public struct MagpieLinearAIService: Sendable {
    public static let defaultBaseURL = "http://127.0.0.1:3425"
    public static let defaultModel = "group/clip-fast"

    private static let sharedSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 45
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config)
    }()

    private static let decoder = JSONDecoder()

    private let session: URLSession

    public init(session: URLSession? = nil) {
        self.session = session ?? Self.sharedSession
    }

    public static func normalizedBaseURL(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { text = defaultBaseURL }
        while text.hasSuffix("/") {
            text.removeLast()
        }
        if text.lowercased().hasSuffix("/v1") {
            text = String(text.dropLast(3))
        }
        return text
    }

    // MARK: - 拉取 Magpie 当前可用模型与路由组

    public func fetchAvailableModels(baseURL: String) async throws -> [MagpieModelOption] {
        let base = Self.normalizedBaseURL(baseURL)
        guard let url = URL(string: "\(base)/v1/models") else {
            throw MagpieAIError.invalidBaseURL(baseURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 8

        let (data, rawResponse): (Data, URLResponse)
        do {
            (data, rawResponse) = try await session.data(for: request)
        } catch {
            throw MagpieAIError.connectionFailed(error.localizedDescription)
        }

        guard let http = rawResponse as? HTTPURLResponse else {
            throw MagpieAIError.connectionFailed("无效 HTTP 响应")
        }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw MagpieAIError.httpError(http.statusCode, String(body.prefix(200)))
        }

        let decoded = try Self.decoder.decode(MagpieModelsResponse.self, from: data)
        let options = decoded.data.map { item in
            let name = (item.display_name?.isEmpty == false) ? item.display_name! : item.id
            return MagpieModelOption(id: item.id, displayName: name)
        }

        return options.sorted { lhs, rhs in
            if lhs.isRoutingGroup != rhs.isRoutingGroup {
                return lhs.isRoutingGroup
            }
            return lhs.id.localizedCaseInsensitiveCompare(rhs.id) == .orderedAscending
        }
    }

    // MARK: - 单轮 LLM 将大白话加工为 Linear 结构化草稿

    public func generateDraft(
        rawInput: String,
        preferredKind: LinearCaptureKind?,
        snapshot: LinearWorkspaceSnapshot,
        baseURL: String,
        model: String
    ) async throws -> LinearAICaptureDraft {
        let trimmedInput = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInput.isEmpty else {
            throw MagpieAIError.emptyInput
        }

        let base = Self.normalizedBaseURL(baseURL)
        guard let url = URL(string: "\(base)/v1/chat/completions") else {
            throw MagpieAIError.invalidBaseURL(baseURL)
        }

        let chosenModel = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? Self.defaultModel
            : model.trimmingCharacters(in: .whitespacesAndNewlines)

        let systemPrompt = Self.buildSystemPrompt(snapshot: snapshot, preferredKind: preferredKind)
        // 不显式传 reasoning_effort，完全遵循用户在 Magpie 路由组中配置的固定思考深度
        let payload: [String: Any] = [
            "model": chosenModel,
            "temperature": 0.2,
            "max_tokens": 512,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": trimmedInput]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, rawResponse): (Data, URLResponse)
        do {
            (data, rawResponse) = try await session.data(for: request)
        } catch {
            throw MagpieAIError.connectionFailed(error.localizedDescription)
        }

        guard let http = rawResponse as? HTTPURLResponse else {
            throw MagpieAIError.connectionFailed("无效 HTTP 响应")
        }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw MagpieAIError.httpError(http.statusCode, String(body.prefix(240)))
        }

        let decoded = try Self.decoder.decode(ChatCompletionsResponse.self, from: data)
        guard let content = decoded.choices.first?.message.content,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MagpieAIError.emptyModelResponse
        }

        var draft = try Self.parseDraft(from: content, snapshot: snapshot)
        if let preferredKind {
            draft.kind = preferredKind
            if preferredKind == .project {
                draft.projectId = nil
                draft.stateId = nil
            }
        }
        return draft
    }

    // MARK: - 紧凑型 System Prompt 构建与纯函数解析

    public static func buildSystemPrompt(
        snapshot: LinearWorkspaceSnapshot,
        preferredKind: LinearCaptureKind?
    ) -> String {
        let teamLines = snapshot.teams.map { team in
            let states = team.sortedStates.map(\.name).joined(separator: ",")
            let desc = compactDescription(team.description, limit: 60)
            return "\(team.key)(\(team.name))\(desc.isEmpty ? "" : ":\(desc)") [\(states)]"
        }.joined(separator: "\n")

        let teamKeyById = Dictionary(uniqueKeysWithValues: snapshot.teams.map { ($0.id, $0.key) })
        let projectLines = snapshot.projects.map { project in
            let keys = project.teamIds.compactMap { teamKeyById[$0] }.joined(separator: "/")
            let desc = compactDescription(project.description, limit: 50)
            return "\(project.name)[\(keys)]\(desc.isEmpty ? "" : ":\(desc)")"
        }.joined(separator: "\n")

        let kindRule: String
        switch preferredKind {
        case .issue: kindRule = "kind 固定为 \"issue\"。"
        case .project: kindRule = "kind 固定为 \"project\"。"
        case nil: kindRule = "默认 kind=\"issue\"；仅明确要求新建独立项目/仓库时设 \"project\"。"
        }

        return """
        把用户输入整理为单个 Linear JSON，只输出合法 JSON 对象，无其他文字。
        Teams:
        \(teamLines)
        Projects:
        \(projectLines.isEmpty ? "(无)" : projectLines)
        规则：\(kindRule) 未立项交易灵感归 TRD 的 Backlog 且 projectName=null；标题精炼中文；description 用简短背景+2~4条 `- [ ]` 清单；priority 0无/1紧急/2高/3中/4低。
        Schema: {"kind":"issue|project","teamKey":"P|TRD","projectName":"项目名或null","stateName":"Backlog|Todo|...","priority":0,"title":"...","description":"...","reasoning":"<=20字归类依据"}
        """
    }

    private static func compactDescription(_ raw: String?, limit: Int) -> String {
        guard let raw else { return "" }
        let singleLine = raw
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard singleLine.count > limit else { return singleLine }
        return String(singleLine.prefix(limit)) + "…"
    }

    public static func parseDraft(
        from rawContent: String,
        snapshot: LinearWorkspaceSnapshot
    ) throws -> LinearAICaptureDraft {
        let jsonString = extractJSONObject(from: rawContent)
        guard let data = jsonString.data(using: .utf8) else {
            throw MagpieAIError.invalidJSONOutput("UTF-8 编码失败")
        }

        let parsed: RawAIDraftDTO
        do {
            parsed = try Self.decoder.decode(RawAIDraftDTO.self, from: data)
        } catch {
            throw MagpieAIError.invalidJSONOutput(error.localizedDescription)
        }

        let kind: LinearCaptureKind = (parsed.kind?.lowercased() == "project") ? .project : .issue

        let matchedTeam = matchTeam(keyOrName: parsed.teamKey, in: snapshot.teams)
            ?? snapshot.teams.first

        guard let team = matchedTeam else {
            throw MagpieAIError.invalidJSONOutput("当前 Linear 工作区中没有可用的 Team")
        }

        var resolvedProjectId: String? = nil
        if kind == .issue,
           let rawProject = parsed.projectName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawProject.isEmpty,
           rawProject.lowercased() != "null",
           rawProject != "无" {
            if let project = matchProject(name: rawProject, teamId: team.id, in: snapshot.projects) {
                resolvedProjectId = project.id
            }
        }

        var resolvedStateId: String? = nil
        if kind == .issue {
            if let rawState = parsed.stateName?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawState.isEmpty,
               let exact = team.states.first(where: { $0.name.caseInsensitiveCompare(rawState) == .orderedSame }) {
                resolvedStateId = exact.id
            } else if let backlog = team.states.first(where: { $0.type == "backlog" }) {
                resolvedStateId = backlog.id
            } else if let unstarted = team.states.first(where: { $0.type == "unstarted" }) {
                resolvedStateId = unstarted.id
            } else {
                resolvedStateId = team.sortedStates.first?.id
            }
        }

        let title = (parsed.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw MagpieAIError.invalidJSONOutput("模型未生成标题")
        }

        let description = (parsed.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let priority = max(0, min(4, parsed.priority ?? 0))
        let reasoning = parsed.reasoning?.trimmingCharacters(in: .whitespacesAndNewlines)

        return LinearAICaptureDraft(
            kind: kind,
            teamId: team.id,
            projectId: resolvedProjectId,
            stateId: resolvedStateId,
            priority: priority,
            title: title,
            description: description,
            reasoning: (reasoning?.isEmpty == false) ? reasoning : nil
        )
    }

    /// 兼容带 <think> 块、```json 代码块或前后缀杂文的模型输出，提取最外层 JSON 对象
    public static func extractJSONObject(from text: String) -> String {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if let start = cleaned.range(of: "<think>"),
           let end = cleaned.range(of: "</think>", range: start.upperBound..<cleaned.endIndex) {
            cleaned.removeSubrange(start.lowerBound..<end.upperBound)
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if let firstBrace = cleaned.firstIndex(of: "{"),
           let lastBrace = cleaned.lastIndex(of: "}"),
           firstBrace <= lastBrace {
            return String(cleaned[firstBrace...lastBrace])
        }
        return cleaned
    }

    private static func matchTeam(keyOrName: String?, in teams: [LinearTeam]) -> LinearTeam? {
        guard let raw = keyOrName?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let byKey = teams.first(where: { $0.key.caseInsensitiveCompare(raw) == .orderedSame }) {
            return byKey
        }
        if let byName = teams.first(where: { $0.name.caseInsensitiveCompare(raw) == .orderedSame }) {
            return byName
        }
        return teams.first(where: {
            $0.name.localizedCaseInsensitiveContains(raw) || raw.localizedCaseInsensitiveContains($0.key)
        })
    }

    private static func matchProject(
        name: String,
        teamId: String,
        in projects: [LinearProject]
    ) -> LinearProject? {
        let sameTeam = projects.filter { $0.teamIds.contains(teamId) }
        if let exact = sameTeam.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return exact
        }
        if let exactAny = projects.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return exactAny
        }
        if let partial = sameTeam.first(where: {
            $0.name.localizedCaseInsensitiveContains(name) || name.localizedCaseInsensitiveContains($0.name)
        }) {
            return partial
        }
        return projects.first(where: {
            $0.name.localizedCaseInsensitiveContains(name) || name.localizedCaseInsensitiveContains($0.name)
        })
    }
}

// MARK: - OpenAI / Magpie Response DTOs

private struct MagpieModelsResponse: Decodable {
    let data: [MagpieModelDTO]
}

private struct MagpieModelDTO: Decodable {
    let id: String
    let display_name: String?
}

private struct ChatCompletionsResponse: Decodable {
    let choices: [ChoiceDTO]
}

private struct ChoiceDTO: Decodable {
    let message: MessageDTO
}

private struct MessageDTO: Decodable {
    let content: String?
}

private struct RawAIDraftDTO: Decodable {
    let kind: String?
    let teamKey: String?
    let projectName: String?
    let stateName: String?
    let priority: Int?
    let title: String?
    let description: String?
    let reasoning: String?
}
