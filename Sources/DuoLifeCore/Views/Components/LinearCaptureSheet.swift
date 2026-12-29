import SwiftUI

/// Linear AI 加工预览与新建弹窗（同时支持 AI 一键整理与离线手动直填）
public struct LinearCaptureSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LinearDataManager.self) private var linearManager

    private let autoGenerateOnAppear: Bool
    private let initialPreferredKind: LinearCaptureKind?
    private let initialProjectId: String?
    private let initialTeamId: String?

    @State private var rawPrompt: String
    @State private var draft: LinearAICaptureDraft
    @State private var isGenerating: Bool = false
    @State private var isSubmitting: Bool = false
    @State private var aiError: String?
    @State private var submitError: String?

    public init(
        initialPrompt: String = "",
        preferredKind: LinearCaptureKind? = nil,
        teamId: String? = nil,
        projectId: String? = nil,
        autoGenerate: Bool = false
    ) {
        self._rawPrompt = State(initialValue: initialPrompt)
        self.initialPreferredKind = preferredKind
        self.initialTeamId = teamId
        self.initialProjectId = projectId
        self.autoGenerateOnAppear = autoGenerate
        self._draft = State(
            initialValue: LinearAICaptureDraft(
                kind: preferredKind ?? .issue,
                teamId: teamId ?? "",
                projectId: projectId,
                stateId: nil,
                priority: 0,
                title: autoGenerate ? "" : initialPrompt,
                description: "",
                reasoning: nil
            )
        )
    }

    private var selectedTeam: LinearTeam? {
        linearManager.teams.first(where: { $0.id == draft.teamId }) ?? linearManager.teams.first
    }

    private var availableProjects: [LinearProject] {
        guard let teamId = selectedTeam?.id else { return [] }
        return linearManager.projects(for: teamId)
    }

    private var availableStates: [LinearWorkflowState] {
        selectedTeam?.sortedStates ?? []
    }

    public var body: some View {
        VStack(spacing: 0) {
            // 顶栏
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(draft.kind == .issue ? "新建 Linear 任务" : "新建 Linear 项目")
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    Text("由本机 Magpie (\(linearManager.magpieModel)) 辅助整理，确认后再写入")
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundColor(.secondary)
                }

                Spacer()

                // 类型切换：任务 (Issue) | 项目 (Project)
                HStack(spacing: 2) {
                    ForEach(LinearCaptureKind.allCases) { kind in
                        let selected = draft.kind == kind
                        Button(action: {
                            switchKind(to: kind)
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: kind.icon)
                                    .font(.system(size: 10, weight: .semibold))
                                Text(kind.title)
                                    .font(.system(size: 11, weight: selected ? .semibold : .medium, design: .rounded))
                            }
                            .foregroundColor(selected ? .primary : .secondary)
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .background(selected ? Theme.innerBackground : Color.clear)
                            .clipShape(Capsule())
                            .shadow(color: selected ? Color.black.opacity(0.06) : .clear, radius: 1, y: 0.5)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2.5)
                .background(Color.primary.opacity(0.06))
                .clipShape(Capsule())

                Button(action: { dismiss() }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .padding(.top, 15)
            .padding(.bottom, 12)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 1. 原始大白话输入 + AI 重新整理区
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("原始想法（大白话）", systemImage: "sparkles")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundColor(Theme.purple)
                            Spacer()
                            Button(action: runAIGeneration) {
                                HStack(spacing: 4) {
                                    if isGenerating {
                                        ProgressView()
                                            .controlSize(.mini)
                                    } else {
                                        Image(systemName: "wand.and.stars")
                                            .font(.system(size: 10.5, weight: .semibold))
                                    }
                                    Text(isGenerating ? "AI 整理中..." : "AI 整理")
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                }
                                .foregroundColor(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Theme.purple)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(isGenerating || rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        TextField("输入你想做的事或想新开的项目，点击「AI 整理」自动归类润色...", text: $rawPrompt, axis: .vertical)
                            .lineLimit(2...4)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5, design: .rounded))
                            .padding(9)
                            .background(Theme.innerBackground)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(Theme.innerBorder, lineWidth: 1)
                            )
                            .cornerRadius(8)

                        if let reasoning = draft.reasoning, !reasoning.isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(Theme.purple)
                                Text("AI 归类建议：\(reasoning)")
                                    .font(.system(size: 11, design: .rounded))
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Theme.purple.opacity(0.08))
                            .cornerRadius(6)
                        }

                        if let aiError {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 11))
                                Text("\(aiError)（你仍可直接编辑下方表单提交）")
                                    .font(.system(size: 11, design: .rounded))
                            }
                            .foregroundColor(Theme.amber)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.amber.opacity(0.1))
                            .cornerRadius(7)
                        }
                    }

                    Divider()

                    // 2. 结构化归属栏（Team / Project / State / Priority）
                    HStack(spacing: 10) {
                        // Team
                        VStack(alignment: .leading, spacing: 4) {
                            Text("团队 (Team)")
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .foregroundColor(.secondary)
                            Picker("", selection: $draft.teamId) {
                                ForEach(linearManager.teams) { team in
                                    Text("\(team.name) (\(team.key))").tag(team.id)
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: .infinity)
                            .onChange(of: draft.teamId) { _, newTeamId in
                                reconcileFieldsForTeamChange(newTeamId)
                            }
                        }

                        if draft.kind == .issue {
                            // Project
                            VStack(alignment: .leading, spacing: 4) {
                                Text("所属项目 (Project)")
                                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                    .foregroundColor(.secondary)
                                Picker("", selection: Binding(
                                    get: { draft.projectId ?? "" },
                                    set: { draft.projectId = $0.isEmpty ? nil : $0 }
                                )) {
                                    Text("无项目（灵感池）").tag("")
                                    ForEach(availableProjects) { project in
                                        Text(project.name).tag(project.id)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity)
                            }

                            // State
                            VStack(alignment: .leading, spacing: 4) {
                                Text("初始状态")
                                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                    .foregroundColor(.secondary)
                                Picker("", selection: Binding(
                                    get: { draft.stateId ?? "" },
                                    set: { draft.stateId = $0.isEmpty ? nil : $0 }
                                )) {
                                    ForEach(availableStates) { state in
                                        Text(state.name).tag(state.id)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity)
                            }
                        }

                        // Priority
                        VStack(alignment: .leading, spacing: 4) {
                            Text("优先级")
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .foregroundColor(.secondary)
                            Picker("", selection: $draft.priority) {
                                Text("无").tag(0)
                                Text("紧急").tag(1)
                                Text("高").tag(2)
                                Text("中").tag(3)
                                Text("低").tag(4)
                            }
                            .labelsHidden()
                            .frame(width: 82)
                        }
                    }

                    // 3. 标题
                    VStack(alignment: .leading, spacing: 5) {
                        Text(draft.kind == .issue ? "任务标题" : "项目名称")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(.secondary)
                        TextField(
                            draft.kind == .issue ? "例如：为 A_Option 增加盘中波动率异常告警" : "例如：IndexSpread_Lab",
                            text: $draft.title
                        )
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    }

                    // 4. 描述（Markdown）
                    VStack(alignment: .leading, spacing: 5) {
                        Text("详细描述 / Checklist (Markdown)")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(.secondary)
                        TextEditor(text: $draft.description)
                            .font(.system(size: 12.5, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .frame(minHeight: 145)
                            .background(Theme.innerBackground)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(Theme.innerBorder, lineWidth: 1)
                            )
                            .cornerRadius(8)
                    }

                    if let submitError {
                        HStack(spacing: 6) {
                            Image(systemName: "xmark.octagon.fill")
                                .font(.system(size: 11.5))
                            Text(submitError)
                                .font(.system(size: 11.5, design: .rounded))
                        }
                        .foregroundColor(Theme.rose)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.rose.opacity(0.1))
                        .cornerRadius(7)
                    }
                }
                .padding(18)
            }

            Divider()

            // 底栏操作
            HStack {
                Button("取消") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                if isGenerating {
                    Text("等待 AI 整理完成...")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundColor(.secondary)
                }

                Button(action: submitToLinear) {
                    HStack(spacing: 5) {
                        if isSubmitting {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "paperplane.fill")
                                .font(.system(size: 11))
                        }
                        Text(draft.kind == .issue ? "写入 Linear 任务 (⌘↩)" : "创建 Linear 项目 (⌘↩)")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(canSubmit ? Theme.accent : Color.secondary.opacity(0.35))
                    .foregroundColor(.white)
                    .cornerRadius(7)
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
                .keyboardShortcut(.return, modifiers: [.command])
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 600, height: 560)
        .onAppear {
            initializeBlankDefaults()
            if autoGenerateOnAppear && !rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                runAIGeneration()
            }
        }
    }

    private var canSubmit: Bool {
        !isSubmitting
            && !isGenerating
            && !draft.teamId.isEmpty
            && !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func initializeBlankDefaults() {
        let blank = linearManager.makeBlankDraft(
            kind: draft.kind,
            teamId: initialTeamId ?? (draft.teamId.isEmpty ? nil : draft.teamId),
            projectId: initialProjectId ?? draft.projectId,
            initialTitle: draft.title
        )
        if draft.teamId.isEmpty {
            draft.teamId = blank.teamId
        }
        if draft.kind == .issue && draft.stateId == nil {
            draft.stateId = blank.stateId
        }
    }

    private func switchKind(to newKind: LinearCaptureKind) {
        draft.kind = newKind
        if newKind == .project {
            draft.projectId = nil
            draft.stateId = nil
        } else if draft.stateId == nil {
            reconcileFieldsForTeamChange(draft.teamId)
        }
    }

    private func reconcileFieldsForTeamChange(_ newTeamId: String) {
        guard let team = linearManager.teams.first(where: { $0.id == newTeamId }) else { return }
        if let projectId = draft.projectId,
           !linearManager.projects(for: newTeamId).contains(where: { $0.id == projectId }) {
            draft.projectId = nil
        }
        if draft.kind == .issue {
            if let stateId = draft.stateId,
               team.states.contains(where: { $0.id == stateId }) {
                return
            }
            draft.stateId = team.states.first(where: { $0.type == "backlog" })?.id
                ?? team.states.first(where: { $0.type == "unstarted" })?.id
                ?? team.sortedStates.first?.id
        }
    }

    private func runAIGeneration() {
        let prompt = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        isGenerating = true
        aiError = nil

        Task {
            do {
                let generated = try await linearManager.generateDraftWithAI(
                    rawInput: prompt,
                    preferredKind: initialPreferredKind
                )
                draft = generated
            } catch {
                aiError = error.localizedDescription
                if draft.title.isEmpty {
                    draft.title = prompt
                }
            }
            isGenerating = false
        }
    }

    private func submitToLinear() {
        guard canSubmit else { return }
        isSubmitting = true
        submitError = nil

        Task {
            do {
                _ = try await linearManager.submitDraft(draft)
                isSubmitting = false
                dismiss()
            } catch {
                submitError = error.localizedDescription
                isSubmitting = false
            }
        }
    }
}
