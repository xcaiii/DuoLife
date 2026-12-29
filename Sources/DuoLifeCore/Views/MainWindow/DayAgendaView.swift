import SwiftUI

public struct DayAgendaView: View {
    @Environment(CalendarDataManager.self) private var dataManager
    private let onCreateItem: () -> Void
    @State private var targetedDay: Date? = nil
    @State private var isCompletedExpanded: Bool = false

    private var selectedDay: Date {
        dataManager.selectedDate
    }

    private var dayItems: [UnifiedItem] {
        dataManager.items(for: selectedDay)
    }

    private var completedItems: [UnifiedItem] {
        dataManager.completedItems(for: selectedDay)
    }

    private var allDayItems: [UnifiedItem] {
        dayItems.filter { $0.isAllDay }
    }

    private var timedItems: [UnifiedItem] {
        dayItems.filter { !$0.isAllDay }
    }

    private var totalItemsCount: Int {
        dayItems.count
    }

    public init(onCreateItem: @escaping () -> Void) {
        self.onCreateItem = onCreateItem
    }

    public var body: some View {
        VStack(spacing: 0) {
            // MARK: - 选中单日标题与快速新建 (与下方待办池标题视觉韵律保持一致)
            HStack(alignment: .center, spacing: 6) {
                Text(DateUtils.formatDayHeader(selectedDay))
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
                    .lineLimit(1)

                if totalItemsCount > 0 {
                    Text("\(totalItemsCount)")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(Capsule())
                }

                Spacer()

                // 快速新建按钮 (+)
                Button(action: {
                    onCreateItem()
                }) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("在此日期新建日程或待办 (⌘N)")
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            Rectangle()
                .fill(Theme.innerBorder.opacity(0.5))
                .frame(height: 1)

            // MARK: - 滚动时间流列表
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    // 1. 历史逾期待办专区 (仅在选中今日时展示)
                    if DateUtils.isToday(selectedDay) && !dataManager.overdueItems.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 5) {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(Theme.rose)
                                Text("历史逾期")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundColor(Theme.rose)
                                Text("\(dataManager.overdueItems.count)")
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Theme.rose.opacity(0.15))
                                    .foregroundColor(Theme.rose)
                                    .clipShape(Capsule())

                                Spacer()

                                Button(action: {
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                                        dataManager.rescheduleAllOverdueToToday()
                                    }
                                }) {
                                    Text("全部顺延至今日")
                                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                        .foregroundColor(Theme.rose)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Theme.rose.opacity(0.10))
                                        .cornerRadius(4)
                                }
                                .buttonStyle(.plain)
                                .help("一键将所有逾期待办移至今天")
                            }
                            .padding(.horizontal, 8)
                            .padding(.top, 4)

                            ForEach(dataManager.overdueItems) { item in
                                ItemRowView(item: item, isCompact: true)
                                    .draggable(item.id)
                            }
                        }
                        .padding(6)
                        .background(Theme.rose.opacity(0.04))
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Theme.rose.opacity(0.15), lineWidth: 1)
                        )
                        .padding(.horizontal, 8)
                    }

                    // 2. 当日具体日程与待办
                    VStack(alignment: .leading, spacing: 4) {
                        let isTargeted = targetedDay != nil && DateUtils.isSameDay(targetedDay, selectedDay)

                        if dayItems.isEmpty && completedItems.isEmpty {
                            VStack(spacing: 6) {
                                Text(isTargeted ? "松开拖拽以安排到此日期" : "当天暂无日程与待办")
                                    .font(.system(size: 11.5, design: .rounded))
                                    .foregroundColor(isTargeted ? Theme.accent : .secondary.opacity(0.6))
                                Text("可从下方待办池拖入任务，或点击右上角「+」新建")
                                    .font(.system(size: 10, design: .rounded))
                                    .foregroundColor(.secondary.opacity(0.5))
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                            .padding(.horizontal, 12)
                            .background(isTargeted ? Theme.accent.opacity(0.12) : Theme.innerBackground.opacity(0.5))
                            .cornerRadius(8)
                            .padding(.horizontal, 8)
                        } else {
                            // 全天事件与全天待办
                            if !allDayItems.isEmpty {
                                SectionHeaderLabel(title: "全天", icon: "sun.max")
                                    .padding(.horizontal, 10)
                                    .padding(.top, 2)

                                ForEach(allDayItems) { item in
                                    ItemRowView(item: item)
                                        .draggable(item.id)
                                }
                            }

                            // 具体时段事件与待办
                            if !timedItems.isEmpty {
                                SectionHeaderLabel(title: "日程规划", icon: "clock")
                                    .padding(.horizontal, 10)
                                    .padding(.top, allDayItems.isEmpty ? 2 : 6)

                                ForEach(timedItems) { item in
                                    ItemRowView(
                                        item: item,
                                        conflictMessage: item.type == .event ? dataManager.conflictMessage(for: item.id) : nil
                                    )
                                    .draggable(item.id)
                                }
                            }

                            // 3. 当日已完成项 (可折叠收起，避免喧宾夺主)
                            if !completedItems.isEmpty {
                                Button(action: {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        isCompletedExpanded.toggle()
                                    }
                                }) {
                                    HStack(spacing: 5) {
                                        Image(systemName: isCompletedExpanded ? "chevron.down" : "chevron.right")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .foregroundColor(.secondary)
                                        Image(systemName: "checkmark.circle")
                                            .font(.system(size: 9.5))
                                            .foregroundColor(.secondary)
                                        Text("已完成 (\(completedItems.count))")
                                            .font(.system(size: 10, weight: .bold, design: .rounded))
                                            .foregroundColor(.secondary)
                                        Spacer()
                                    }
                                }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 10)
                                .padding(.top, 8)

                                if isCompletedExpanded {
                                    ForEach(completedItems) { item in
                                        ItemRowView(item: item)
                                            .opacity(0.48)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(targetedDay != nil ? Theme.accent.opacity(0.06) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(targetedDay != nil ? Theme.accent : Color.clear, lineWidth: 1.5)
                    )
                    .dropDestination(for: String.self) { droppedIDs, _ in
                        guard let id = droppedIDs.first else { return false }
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                            dataManager.scheduleItem(byID: id, to: selectedDay)
                        }
                        return true
                    } isTargeted: { targeted in
                        withAnimation(.easeInOut(duration: 0.15)) {
                            targetedDay = targeted ? selectedDay : nil
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct SectionHeaderLabel: View {
    let title: String
    let icon: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9.5))
                .foregroundColor(.secondary.opacity(0.7))
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundColor(.secondary.opacity(0.8))
            Spacer()
        }
    }
}
