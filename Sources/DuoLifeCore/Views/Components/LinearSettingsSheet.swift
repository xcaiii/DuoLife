import SwiftUI
import AppKit

/// Linear 凭证（Keychain）与本机 Magpie 模型设置弹窗
public struct LinearSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LinearDataManager.self) private var linearManager

    @State private var apiKeyInput: String = ""
    @State private var hasStoredKey: Bool = false
    @State private var magpieBaseURL: String = ""
    @State private var magpieModel: String = ""
    @State private var statusMessage: String?
    @State private var statusIsError: Bool = false
    @State private var isSaving: Bool = false

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            // 顶栏
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Linear 与 Magpie 设置")
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    Text("API Key 仅保存在本机 macOS 钥匙串，不写入配置文件")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundColor(.secondary)
                }

                Spacer()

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
            .padding(.top, 16)
            .padding(.bottom, 12)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 1. Linear Personal API Key
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("Linear Personal API Key", systemImage: "key.fill")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            Spacer()
                            if hasStoredKey {
                                Text("已安全保存")
                                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                    .foregroundColor(Theme.emerald)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Theme.emerald.opacity(0.12))
                                    .clipShape(Capsule())
                            }
                        }

                        SecureField(
                            hasStoredKey ? "已保存（留空则保持不变，输入新 Key 可覆盖）" : "粘贴 lin_api_ 开头的 Personal API Key",
                            text: $apiKeyInput
                        )
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))

                        HStack(spacing: 10) {
                            Button(action: {
                                if let url = URL(string: "https://linear.app/settings/account/security") {
                                    NSWorkspace.shared.open(url)
                                }
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.up.right.square")
                                        .font(.system(size: 10.5))
                                    Text("前往 Linear 获取 Key")
                                        .font(.system(size: 11, weight: .medium, design: .rounded))
                                }
                                .foregroundColor(Theme.accent)
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            if hasStoredKey {
                                Button(role: .destructive, action: clearKey) {
                                    Text("清除 Key")
                                        .font(.system(size: 11, weight: .medium, design: .rounded))
                                        .foregroundColor(Theme.rose)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Divider()

                    // 2. Magpie 本地网关设置
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Magpie AI 加工接口", systemImage: "sparkles")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))

                        VStack(alignment: .leading, spacing: 4) {
                            Text("本地网关地址")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundColor(.secondary)
                            TextField("http://127.0.0.1:3425", text: $magpieBaseURL)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("模型 / 路由组 ID")
                                    .font(.system(size: 11, weight: .medium, design: .rounded))
                                    .foregroundColor(.secondary)
                                Spacer()
                                Button(action: loadModels) {
                                    HStack(spacing: 4) {
                                        if linearManager.isLoadingModels {
                                            ProgressView()
                                                .controlSize(.mini)
                                        } else {
                                            Image(systemName: "arrow.triangle.2.circlepath")
                                                .font(.system(size: 10))
                                        }
                                        Text("读取 Magpie 模型")
                                            .font(.system(size: 11, weight: .medium, design: .rounded))
                                    }
                                    .foregroundColor(Theme.accent)
                                }
                                .buttonStyle(.plain)
                                .disabled(linearManager.isLoadingModels)
                            }

                            TextField("group/clip-fast", text: $magpieModel)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))

                            if let loadErr = linearManager.modelLoadError {
                                Text(loadErr)
                                    .font(.system(size: 10.5, design: .rounded))
                                    .foregroundColor(Theme.rose)
                            }

                            if !linearManager.availableModels.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("快速选择（路由组优先）：")
                                        .font(.system(size: 10.5, design: .rounded))
                                        .foregroundColor(.secondary)

                                    let topOptions = Array(linearManager.availableModels.prefix(12))
                                    FlowWrapStack(spacing: 6) {
                                        ForEach(topOptions) { option in
                                            let selected = magpieModel == option.id
                                            Button(action: {
                                                magpieModel = option.id
                                            }) {
                                                HStack(spacing: 4) {
                                                    if option.isRoutingGroup {
                                                        Image(systemName: "point.3.connected.trianglepath.dotted")
                                                            .font(.system(size: 9))
                                                    }
                                                    Text(option.id)
                                                        .font(.system(size: 10.5, weight: selected ? .semibold : .regular, design: .monospaced))
                                                }
                                                .foregroundColor(selected ? .white : .primary)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(selected ? Theme.accent : Color.primary.opacity(0.06))
                                                .clipShape(Capsule())
                                            }
                                            .buttonStyle(.plain)
                                            .help(option.displayName)
                                        }
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }
                    }

                    if let statusMessage {
                        HStack(spacing: 6) {
                            Image(systemName: statusIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .font(.system(size: 11.5))
                            Text(statusMessage)
                                .font(.system(size: 11.5, design: .rounded))
                        }
                        .foregroundColor(statusIsError ? Theme.rose : Theme.emerald)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background((statusIsError ? Theme.rose : Theme.emerald).opacity(0.1))
                        .cornerRadius(8)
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

                Button(action: saveAndSync) {
                    HStack(spacing: 5) {
                        if isSaving {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text("保存并同步 Linear")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Theme.accent)
                    .foregroundColor(.white)
                    .cornerRadius(7)
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
                .keyboardShortcut(.return, modifiers: [.command])
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 480, height: 470)
        .onAppear {
            hasStoredKey = linearManager.hasAPIKey
            magpieBaseURL = linearManager.magpieBaseURL
            magpieModel = linearManager.magpieModel
            if linearManager.availableModels.isEmpty {
                loadModels()
            }
        }
    }

    private func loadModels() {
        linearManager.magpieBaseURL = MagpieLinearAIService.normalizedBaseURL(magpieBaseURL)
        Task {
            await linearManager.refreshMagpieModels()
        }
    }

    private func clearKey() {
        do {
            try linearManager.clearAPIKey()
            hasStoredKey = false
            apiKeyInput = ""
            statusIsError = false
            statusMessage = "已从钥匙串移除 Linear API Key"
        } catch {
            statusIsError = true
            statusMessage = error.localizedDescription
        }
    }

    private func saveAndSync() {
        isSaving = true
        statusMessage = nil

        linearManager.magpieBaseURL = MagpieLinearAIService.normalizedBaseURL(magpieBaseURL)
        let trimmedModel = magpieModel.trimmingCharacters(in: .whitespacesAndNewlines)
        linearManager.magpieModel = trimmedModel.isEmpty ? MagpieLinearAIService.defaultModel : trimmedModel

        let trimmedKey = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty {
            do {
                try linearManager.saveAPIKey(trimmedKey)
                hasStoredKey = true
                apiKeyInput = ""
            } catch {
                isSaving = false
                statusIsError = true
                statusMessage = error.localizedDescription
                return
            }
        }

        Task {
            if linearManager.hasAPIKey {
                await linearManager.refresh(forceFull: true)
                if let err = linearManager.errorMessage {
                    statusIsError = true
                    statusMessage = err
                    isSaving = false
                    return
                }
                isSaving = false
                dismiss()
            } else {
                isSaving = false
                statusIsError = false
                statusMessage = "已保存 Magpie 设置（尚未填写 Linear API Key）"
            }
        }
    }
}

/// 简易自适应换行布局（用于模型快捷胶囊）
private struct FlowWrapStack: Layout {
    let spacing: CGFloat

    init(spacing: CGFloat = 6) {
        self.spacing = spacing
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 420
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
