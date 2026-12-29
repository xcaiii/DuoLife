import SwiftUI

public struct QuickActionPills: View {
    let item: UnifiedItem
    let showDatePills: Bool

    @Environment(CalendarDataManager.self) private var dataManager

    public init(item: UnifiedItem, showDatePills: Bool = true, onEdit: (() -> Void)? = nil) {
        self.item = item
        self.showDatePills = showDatePills
    }

    public var body: some View {
        HStack(spacing: 4) {
            if showDatePills {
                // 排期到今天
                Button(action: {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                        dataManager.scheduleToToday(item)
                    }
                }) {
                    Text("今日")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.accent.opacity(0.12))
                        .foregroundColor(Theme.accent)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("安排到今天")

                // 排期到明天
                Button(action: {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                        dataManager.scheduleToTomorrow(item)
                    }
                }) {
                    Text("明日")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.purple.opacity(0.12))
                        .foregroundColor(Theme.purple)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("安排到明天")
            }

            // 仅在明确有优先级时展示小徽标 (避免在空优先级时常驻无意义的「无」字按钮)
            if item.type == .reminder && item.priority > 0 {
                Button(action: {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                        dataManager.cyclePriority(item)
                    }
                }) {
                    HStack(spacing: 2) {
                        Circle()
                            .fill(priorityColor(item.priority))
                            .frame(width: 4, height: 4)
                        Text(priorityLabel(item.priority))
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(priorityColor(item.priority).opacity(0.12))
                    .foregroundColor(priorityColor(item.priority))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("优先级：\(priorityLabel(item.priority))（点击切换）")
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .layoutPriority(1)
    }

    private func priorityLabel(_ priority: Int) -> String {
        switch priority {
        case 1...4: return "高"
        case 5: return "中"
        case 6...9: return "低"
        default: return "无"
        }
    }

    private func priorityColor(_ priority: Int) -> Color {
        switch priority {
        case 1...4: return Theme.rose
        case 5: return Theme.amber
        case 6...9: return Theme.accent
        default: return .secondary.opacity(0.7)
        }
    }
}

