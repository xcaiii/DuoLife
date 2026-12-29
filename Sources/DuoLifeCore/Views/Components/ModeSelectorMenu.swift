import SwiftUI

public struct ModeSelectorMenu: View {
    @Environment(CalendarDataManager.self) private var dataManager
    @Binding var showingFilterPopover: Bool
    var onOpenLinearSettings: (() -> Void)?

    public init(
        showingFilterPopover: Binding<Bool>,
        onOpenLinearSettings: (() -> Void)? = nil
    ) {
        self._showingFilterPopover = showingFilterPopover
        self.onOpenLinearSettings = onOpenLinearSettings
    }

    public var body: some View {
        HStack(spacing: 8) {
            // MARK: - 1-Click 直接切换模式胶囊 (Work | Life)
            HStack(spacing: 2) {
                modePill(for: .work)
                modePill(for: .life)
            }
            .padding(2.5)
            .background(Color.primary.opacity(0.06))
            .clipShape(Capsule())

            // MARK: - 独立预设设置按键 (1-Click 打开默认展示与清单配置，弹窗直接吸附在此按钮下方)
            Button(action: {
                showingFilterPopover.toggle()
            }) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(showingFilterPopover ? Theme.accent : .secondary)
                    .frame(width: 28, height: 28)
                    .background(showingFilterPopover ? Theme.accent.opacity(0.12) : Color.primary.opacity(0.05))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("配置 Work / Life 默认展示的日历与待办事项预设")
            .popover(isPresented: $showingFilterPopover, arrowEdge: .bottom) {
                FilterSettingsView(onOpenLinearSettings: {
                    showingFilterPopover = false
                    onOpenLinearSettings?()
                })
            }
        }
    }

    @ViewBuilder
    private func modePill(for mode: AppMode) -> some View {
        let isSelected = dataManager.currentMode == mode
        Button(action: {
            if !isSelected {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.75)) {
                    dataManager.switchMode(to: mode)
                }
            }
        }) {
            HStack(spacing: 5) {
                Circle()
                    .fill(isSelected ? mode.tintColor : Color.secondary.opacity(0.35))
                    .frame(width: 6, height: 6)

                Text(mode.englishTitle)
                    .font(.system(size: 12, weight: isSelected ? .bold : .semibold, design: .rounded))
                    .foregroundColor(isSelected ? .primary : .secondary)
            }
            .frame(minWidth: 56)
            .frame(height: 24)
            .padding(.horizontal, 8)
            .background(isSelected ? Theme.cardBackground : Color.clear)
            .clipShape(Capsule())
            .shadow(color: isSelected ? Color.black.opacity(0.10) : Color.clear, radius: 2, y: 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("切换至 \(mode.englishTitle) 模式 (聚焦\(mode.title))")
    }
}
