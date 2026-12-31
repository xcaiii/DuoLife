import SwiftUI
import EventKit

public enum BoardGroupingMode: String, CaseIterable, Identifiable, Sendable {
    case workflow = "workflow"
    case list = "list"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .workflow: return "按进度"
        case .list: return "按清单"
        }
    }

    public var icon: String {
        switch self {
        case .workflow: return "rectangle.split.3x1"
        case .list: return "list.bullet.rectangle"
        }
    }
}

public struct TodoBoardView: View {
    @Environment(CalendarDataManager.self) private var dataManager
    let groupingMode: BoardGroupingMode
    let highPriorityOnly: Bool

    @State private var itemToEdit: UnifiedItem? = nil

    public init(groupingMode: BoardGroupingMode, highPriorityOnly: Bool = false) {
        self.groupingMode = groupingMode
        self.highPriorityOnly = highPriorityOnly
    }

    private func applyPriorityFilter(_ items: [UnifiedItem]) -> [UnifiedItem] {
        guard highPriorityOnly else { return items }
        return items.filter { $0.priority >= 1 && $0.priority <= 4 }
    }

    public var body: some View {
        Group {
            switch groupingMode {
            case .workflow:
                workflowBoard
            case .list:
                listBoard
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.calendarCanvasBackground)
        .sheet(item: $itemToEdit) { item in
            ItemEditSheet(item: item, defaultDate: item.startDate ?? dataManager.selectedDate)
        }
    }

    // MARK: - 维度一：按时间进度 4 列看板（待排期 / 今日聚焦 / 即将到来 / 近期已完成）

    private var workflowBoard: some View {
        let todayStart = DateUtils.startOfDay(for: Date())
        let tomorrowStart = DateUtils.addDays(1, to: todayStart)

        let backlog = applyPriorityFilter(dataManager.backlogItems)
        let overdue = applyPriorityFilter(dataManager.overdueItems)
        let dueToday = applyPriorityFilter(
            dataManager.allActiveIncompleteReminders.filter { item in
                guard let d = item.startDate else { return false }
                return d >= todayStart && d < tomorrowStart
            }
        )
        let todayFocus = overdue + dueToday
        let upcoming = applyPriorityFilter(
            dataManager.allActiveIncompleteReminders.filter { item in
                guard let d = item.startDate else { return false }
                return d >= tomorrowStart
            }
        )
        let completed = applyPriorityFilter(dataManager.recentCompletedReminders)

        return GeometryReader { geo in
            let horizontalPadding: CGFloat = 14
            let spacing: CGFloat = 10
            let minColWidth: CGFloat = 230
            let fittedWidth = (geo.size.width - horizontalPadding * 2 - spacing * 3) / 4.0
            let colWidth = max(minColWidth, fittedWidth)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: spacing) {
                    BoardColumnView(
                        title: "待排期",
                        subtitle: "未设截止日",
                        icon: "tray",
                        accentColor: .secondary,
                        items: backlog,
                        showListBadge: true,
                        quickAddPlaceholder: "添加到待办池 (支持智能日期)",
                        headerActionTitle: nil,
                        onHeaderAction: nil,
                        onQuickAdd: { rawText in
                            quickCreateReminder(rawText: rawText, fallbackDueDate: nil, calendarID: nil)
                        },
                        onDropItemID: { id in
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
                                dataManager.moveReminderOnBoard(byID: id, toDueDate: nil)
                            }
                        },
                        onEditItem: { itemToEdit = $0 }
                    )
                    .frame(width: colWidth, height: max(200, geo.size.height - 24))

                    BoardColumnView(
                        title: "今日聚焦",
                        subtitle: overdue.isEmpty ? "今日待办" : "含 \(overdue.count) 项逾期",
                        icon: "sun.max.fill",
                        accentColor: overdue.isEmpty ? Theme.accent : Theme.rose,
                        items: todayFocus,
                        showListBadge: true,
                        quickAddPlaceholder: "添加今日待办...",
                        headerActionTitle: overdue.isEmpty ? nil : "逾期全转今日",
                        onHeaderAction: overdue.isEmpty ? nil : {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
                                dataManager.rescheduleAllOverdueToToday()
                            }
                        },
                        onQuickAdd: { rawText in
                            quickCreateReminder(rawText: rawText, fallbackDueDate: todayStart, calendarID: nil)
                        },
                        onDropItemID: { id in
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
                                dataManager.moveReminderOnBoard(byID: id, toDueDate: todayStart)
                            }
                        },
                        onEditItem: { itemToEdit = $0 }
                    )
                    .frame(width: colWidth, height: max(200, geo.size.height - 24))

                    BoardColumnView(
                        title: "即将到来",
                        subtitle: "已排期后续",
                        icon: "calendar.badge.clock",
                        accentColor: Theme.amber,
                        items: upcoming,
                        showListBadge: true,
                        quickAddPlaceholder: "添加明日/后续待办...",
                        headerActionTitle: nil,
                        onHeaderAction: nil,
                        onQuickAdd: { rawText in
                            quickCreateReminder(rawText: rawText, fallbackDueDate: tomorrowStart, calendarID: nil)
                        },
                        onDropItemID: { id in
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
                                dataManager.moveReminderOnBoard(byID: id, toDueDate: tomorrowStart)
                            }
                        },
                        onEditItem: { itemToEdit = $0 }
                    )
                    .frame(width: colWidth, height: max(200, geo.size.height - 24))

                    BoardColumnView(
                        title: "近期已完成",
                        subtitle: "拖入即可完工",
                        icon: "checkmark.circle.fill",
                        accentColor: Theme.emerald,
                        items: completed,
                        showListBadge: true,
                        quickAddPlaceholder: nil,
                        headerActionTitle: nil,
                        onHeaderAction: nil,
                        onQuickAdd: nil,
                        onDropItemID: { id in
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
                                dataManager.setReminderCompletion(byID: id, completed: true)
                            }
                        },
                        onEditItem: { itemToEdit = $0 }
                    )
                    .frame(width: colWidth, height: max(200, geo.size.height - 24))
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
        }
    }

    // MARK: - 维度二：按 Apple Reminders 清单分列看板

    private var listBoard: some View {
        let lists = dataManager.activeReminderLists.isEmpty ? dataManager.allReminderLists : dataManager.activeReminderLists
        let allIncomplete = applyPriorityFilter(dataManager.allActiveIncompleteReminders)
        let byListID = Dictionary(grouping: allIncomplete, by: \.listID)

        return GeometryReader { geo in
            if lists.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checklist")
                        .font(.system(size: 32))
                        .foregroundColor(.secondary.opacity(0.4))
                    Text("当前模式下暂无可用提醒事项清单")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(.secondary)
                    Text("点击顶部模式旁的设置按钮可配置当前模式显示的清单")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundColor(.secondary.opacity(0.75))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let horizontalPadding: CGFloat = 14
                let spacing: CGFloat = 10
                let count = CGFloat(max(1, lists.count))
                let fittedWidth = (geo.size.width - horizontalPadding * 2 - spacing * (count - 1)) / count
                let colWidth = min(340, max(248, fittedWidth))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: spacing) {
                        ForEach(lists, id: \.calendarIdentifier) { list in
                            let listID = list.calendarIdentifier
                            let listColor = Color(cgColor: list.cgColor)
                            let items = byListID[listID] ?? []

                            BoardColumnView(
                                title: list.title,
                                subtitle: nil,
                                icon: nil,
                                accentColor: listColor,
                                items: items,
                                showListBadge: false,
                                quickAddPlaceholder: "新建至「\(list.title)」...",
                                headerActionTitle: nil,
                                onHeaderAction: nil,
                                onQuickAdd: { rawText in
                                    quickCreateReminder(rawText: rawText, fallbackDueDate: nil, calendarID: listID)
                                },
                                onDropItemID: { id in
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
                                        if let dropped = dataManager.findItem(byID: id), dropped.isCompleted {
                                            dataManager.setReminderCompletion(byID: id, completed: false)
                                        }
                                        dataManager.moveReminder(byID: id, toCalendarID: listID)
                                    }
                                },
                                onEditItem: { itemToEdit = $0 }
                            )
                            .frame(width: colWidth, height: max(200, geo.size.height - 24))
                        }
                    }
                    .padding(.horizontal, horizontalPadding)
                    .padding(.vertical, 12)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func quickCreateReminder(rawText: String, fallbackDueDate: Date?, calendarID: String?) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let nlp = NaturalLanguageParser.shared.parse(trimmed)
        let targetDate = nlp.parsedDate ?? fallbackDueDate
        let isAllDay = nlp.parsedDate != nil ? !nlp.hasSpecificTime : true
        let targetListID = calendarID ?? dataManager.defaultReminderListID(for: dataManager.currentMode)

        dataManager.createReminder(
            title: nlp.cleanTitle,
            dueDate: targetDate,
            isAllDay: isAllDay,
            priority: nlp.priority,
            calendarID: targetListID,
            notes: nil
        )
    }
}

// MARK: - 看板单列容器 (支持内联新建、拖放高亮、无滚动条清爽滚动)

private struct BoardColumnView: View {
    let title: String
    let subtitle: String?
    let icon: String?
    let accentColor: Color
    let items: [UnifiedItem]
    let showListBadge: Bool
    let quickAddPlaceholder: String?
    let headerActionTitle: String?
    let onHeaderAction: (() -> Void)?
    let onQuickAdd: ((String) -> Void)?
    let onDropItemID: (String) -> Void
    let onEditItem: (UnifiedItem) -> Void

    @State private var isDropTargeted: Bool = false
    @State private var quickAddText: String = ""
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 列头
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(accentColor)
                } else {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 8, height: 8)
                }

                Text(title)
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
                    .lineLimit(1)

                Text("\(items.count)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Color.primary.opacity(0.06))
                    .clipShape(Capsule())

                Spacer(minLength: 4)

                if let actionTitle = headerActionTitle, let onHeaderAction {
                    Button(action: onHeaderAction) {
                        Text(actionTitle)
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundColor(Theme.rose)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.rose.opacity(0.12))
                            .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                } else if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10, design: .rounded))
                        .foregroundColor(.secondary.opacity(0.75))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 8)

            // 列内快速新建框
            if let placeholder = quickAddPlaceholder, let onQuickAdd {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(isInputFocused ? accentColor : .secondary.opacity(0.7))

                    TextField(placeholder, text: $quickAddText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .focused($isInputFocused)
                        .onSubmit {
                            let text = quickAddText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !text.isEmpty else { return }
                            onQuickAdd(text)
                            quickAddText = ""
                        }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5.5)
                .background(Theme.innerBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(isInputFocused ? accentColor.opacity(0.6) : Theme.innerBorder, lineWidth: 1)
                )
                .cornerRadius(7)
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }

            Rectangle()
                .fill(Theme.gridBorderColor.opacity(0.6))
                .frame(height: 0.5)

            // 卡片纵向列表
            if items.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Text(isDropTargeted ? "松手放置到此列" : "暂无事项")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundColor(isDropTargeted ? accentColor : .secondary.opacity(0.55))
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 6) {
                        ForEach(items) { item in
                            BoardTaskCard(
                                item: item,
                                showListBadge: showListBadge,
                                onEdit: { onEditItem(item) }
                            )
                            .draggable(item.id)
                        }
                    }
                    .padding(8)
                }
                .scrollIndicators(.hidden)
            }
        }
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(isDropTargeted ? accentColor.opacity(0.06) : Theme.sidebarBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(isDropTargeted ? accentColor.opacity(0.75) : Theme.gridBorderColor.opacity(0.8), lineWidth: isDropTargeted ? 1.5 : 0.8)
        )
        .dropDestination(for: String.self) { droppedIDs, _ in
            guard let id = droppedIDs.first else { return false }
            onDropItemID(id)
            return true
        } isTargeted: { targeted in
            withAnimation(.easeInOut(duration: 0.14)) {
                isDropTargeted = targeted
            }
        }
    }
}

// MARK: - 看板任务卡片 (BoardTaskCard)

private struct BoardTaskCard: View {
    let item: UnifiedItem
    let showListBadge: Bool
    let onEdit: () -> Void

    @Environment(CalendarDataManager.self) private var dataManager
    @State private var isHovered: Bool = false

    private var dueBadge: (text: String, color: Color)? {
        guard let due = item.startDate else { return nil }
        let cal = DateUtils.calendar
        let todayStart = cal.startOfDay(for: Date())
        let dueDay = cal.startOfDay(for: due)

        if item.isCompleted {
            return (DateUtils.formatMonthDay(due), .secondary)
        }
        if dueDay < todayStart {
            let days = cal.dateComponents([.day], from: dueDay, to: todayStart).day ?? 1
            return ("逾期\(days)天", Theme.rose)
        }
        if DateUtils.isToday(due) {
            if let time = item.timeText {
                return ("今天 \(time)", Theme.accent)
            }
            return ("今天", Theme.accent)
        }
        if DateUtils.isTomorrow(due) {
            if let time = item.timeText {
                return ("明天 \(time)", Theme.amber)
            }
            return ("明天", Theme.amber)
        }
        let dateStr = DateUtils.formatMonthDay(due)
        if let time = item.timeText {
            return ("\(dateStr) \(time)", .secondary)
        }
        return (dateStr, .secondary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 7) {
                Button(action: {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.7)) {
                        dataManager.toggleReminderCompletion(item)
                    }
                }) {
                    Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 14))
                        .foregroundColor(item.isCompleted ? Theme.emerald.opacity(0.85) : item.listColor)
                        .padding(.top, 1)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(item.displayTitle)
                            .font(.system(size: 12, weight: .medium))
                            .strikethrough(item.isCompleted)
                            .foregroundColor(item.isCompleted ? .secondary.opacity(0.6) : .primary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 2)

                        if item.isRecurring {
                            Image(systemName: "repeat")
                                .font(.system(size: 9))
                                .foregroundColor(.secondary)
                                .help(item.recurrence?.summaryText ?? "周期性重复")
                        }

                        if item.priority > 0 && !item.isCompleted {
                            Text(priorityText(item.priority))
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(priorityColor(item.priority))
                        }
                    }

                    if let notes = item.cleanNotes {
                        Text(notes)
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary.opacity(0.75))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }

            // 底部元数据胶囊行：日期 + 位置 + 清单徽标 + 悬停快捷操作
            let badge = dueBadge
            let hasFooter = badge != nil || item.location != nil || (showListBadge && !item.listName.isEmpty) || isHovered
            if hasFooter {
                HStack(spacing: 5) {
                    if let badge {
                        HStack(spacing: 3) {
                            Image(systemName: "calendar")
                                .font(.system(size: 8.5))
                            Text(badge.text)
                                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        }
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(badge.color.opacity(0.12))
                        .foregroundColor(badge.color)
                        .clipShape(Capsule())
                    }

                    if let location = item.location, !location.title.isEmpty {
                        HStack(spacing: 2.5) {
                            Image(systemName: location.hasCoordinates ? "mappin.and.ellipse" : "location")
                                .font(.system(size: 8))
                            Text(location.displayText)
                                .font(.system(size: 9.5, design: .rounded))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Theme.emerald.opacity(0.10))
                        .foregroundColor(Theme.emerald)
                        .clipShape(Capsule())
                        .help(location.displayText)
                    }

                    if showListBadge && !item.listName.isEmpty {
                        HStack(spacing: 3) {
                            Circle()
                                .fill(item.listColor)
                                .frame(width: 5, height: 5)
                            Text(item.listName)
                                .font(.system(size: 9.5, design: .rounded))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.045))
                        .clipShape(Capsule())
                    }

                    Spacer(minLength: 2)

                    if isHovered {
                        if !item.isCompleted && (item.startDate == nil || !DateUtils.isToday(item.startDate!)) {
                            Button(action: {
                                withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                                    dataManager.scheduleToToday(item)
                                }
                            }) {
                                Text("今")
                                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(Theme.accent)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Theme.accent.opacity(0.12))
                                    .cornerRadius(4)
                            }
                            .buttonStyle(.plain)
                            .help("排期到今天")
                        }

                        Button(action: onEdit) {
                            Image(systemName: "pencil")
                                .font(.system(size: 9.5))
                                .foregroundColor(.secondary)
                                .frame(width: 18, height: 18)
                                .background(Color.primary.opacity(0.06))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("编辑详情")
                    }
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.innerBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(isHovered ? Theme.accent.opacity(0.35) : Theme.innerBorder, lineWidth: 0.9)
        )
        .shadow(color: Color.black.opacity(isHovered ? 0.06 : 0.025), radius: isHovered ? 4 : 2, y: 1)
        .opacity(item.isCompleted ? 0.78 : 1.0)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2) {
            onEdit()
        }
        .contextMenu {
            Button(action: onEdit) {
                Label("编辑详情", systemImage: "pencil")
            }

            Button(action: {
                dataManager.toggleReminderCompletion(item)
            }) {
                Label(item.isCompleted ? "恢复为未完成" : "标记为已完成", systemImage: item.isCompleted ? "circle" : "checkmark.circle")
            }

            Divider()

            Button(action: {
                dataManager.moveReminderOnBoard(byID: item.id, toDueDate: DateUtils.startOfDay(for: Date()))
            }) {
                Label("排期到今天", systemImage: "sun.max")
            }

            Button(action: {
                dataManager.moveReminderOnBoard(byID: item.id, toDueDate: DateUtils.addDays(1, to: Date()))
            }) {
                Label("排期到明天", systemImage: "sunrise")
            }

            Button(action: {
                dataManager.moveReminderOnBoard(byID: item.id, toDueDate: nil)
            }) {
                Label("退回待排期池", systemImage: "tray.and.arrow.down")
            }

            Menu("切换优先级") {
                Button("高优先级 (!!!)") { dataManager.setReminderPriority(item, priority: 1) }
                Button("中优先级 (!!)") { dataManager.setReminderPriority(item, priority: 5) }
                Button("低优先级 (!)") { dataManager.setReminderPriority(item, priority: 9) }
                Button("无优先级") { dataManager.setReminderPriority(item, priority: 0) }
            }

            let lists = dataManager.activeReminderLists.isEmpty ? dataManager.allReminderLists : dataManager.activeReminderLists
            if !lists.isEmpty {
                Menu("移动到清单") {
                    ForEach(lists, id: \.calendarIdentifier) { list in
                        Button(list.title) {
                            dataManager.moveReminder(byID: item.id, toCalendarID: list.calendarIdentifier)
                        }
                    }
                }
            }

            Divider()

            Button(role: .destructive, action: {
                dataManager.deleteItem(item)
            }) {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func priorityText(_ p: Int) -> String {
        switch p {
        case 1...4: return "!!!"
        case 5: return "!!"
        case 6...9: return "!"
        default: return ""
        }
    }

    private func priorityColor(_ p: Int) -> Color {
        switch p {
        case 1...4: return Theme.rose
        case 5: return Theme.amber
        case 6...9: return Theme.accent
        default: return .secondary
        }
    }
}
