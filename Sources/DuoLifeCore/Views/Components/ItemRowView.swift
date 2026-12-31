import SwiftUI

public struct ItemRowView: View {
    let item: UnifiedItem
    let isCompact: Bool
    let showListBadge: Bool
    let showDatePills: Bool
    let conflictMessage: String?
    @State private var isHovered: Bool = false
    @State private var showingEditSheet: Bool = false

    @Environment(CalendarDataManager.self) private var dataManager

    public init(
        item: UnifiedItem,
        isCompact: Bool = false,
        showListBadge: Bool = true,
        showDatePills: Bool = false,
        conflictMessage: String? = nil
    ) {
        self.item = item
        self.isCompact = isCompact
        self.showListBadge = showListBadge
        self.showDatePills = showDatePills
        self.conflictMessage = conflictMessage
    }

    private var hasSubtitle: Bool {
        if item.type == .event {
            return true
        }
        if item.timeText != nil {
            return true
        }
        if item.cleanNotes != nil {
            return true
        }
        if item.location != nil {
            return true
        }
        if showListBadge && !item.listName.isEmpty {
            return true
        }
        return false
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if item.type == .reminder {
                // 待办事项勾选圈
                Button(action: {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.65)) {
                        dataManager.toggleReminderCompletion(item)
                    }
                }) {
                    Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: isCompact ? 14 : 16))
                        .foregroundColor(item.isCompleted ? .secondary : item.listColor)
                }
                .buttonStyle(.plain)
            } else {
                // 日程指示色条（若冲突则高亮警示色，平时为主色条）
                RoundedRectangle(cornerRadius: 2)
                    .fill(conflictMessage != nil ? Theme.rose : item.listColor)
                    .frame(width: 3.5, height: isCompact ? 14 : (hasSubtitle ? 22 : 16))
            }

            // 内容与时间/备注
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 6) {
                    Text(item.displayTitle)
                        .font(.system(size: isCompact ? 12 : 13, weight: item.type == .event ? .medium : .regular))
                        .strikethrough(item.isCompleted)
                        .foregroundColor(item.isCompleted ? .secondary.opacity(0.6) : .primary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if let conflictMsg = conflictMessage {
                        HStack(spacing: 2.5) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 8))
                            Text("冲突")
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        }
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(Theme.rose.opacity(0.18))
                        .foregroundColor(Theme.rose)
                        .clipShape(Capsule())
                        .help(conflictMsg)
                    }

                    if item.isRecurring {
                        Image(systemName: "repeat")
                            .font(.system(size: 9.5))
                            .foregroundColor(.secondary)
                            .help(item.recurrence?.summaryText ?? "周期性重复")
                    }

                    if item.type == .reminder && item.priority > 0 && !item.isCompleted {
                        Text(priorityBadge(item.priority))
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(priorityColor(item.priority))
                    }
                }

                // 仅在有时间、备注或需要列表徽标时展示第二行
                if hasSubtitle {
                    HStack(spacing: 6) {
                        if item.type == .event {
                            Text(item.timeRangeText)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(item.listColor.opacity(0.12))
                                .foregroundColor(item.listColor)
                                .clipShape(Capsule())
                        } else if let timeStr = item.timeText {
                            Text(timeStr)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundColor(.secondary)
                        }

                        // 显示位置/地理围栏信息
                        if let location = item.location, !location.title.isEmpty {
                            HStack(spacing: 2.5) {
                                Image(systemName: location.hasCoordinates ? "mappin.and.ellipse" : "location")
                                    .font(.system(size: 8.5))
                                Text(location.displayText)
                                    .font(.system(size: 10))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            .foregroundColor(.secondary.opacity(0.85))
                            .help(location.displayText)
                        }

                        // 优先显示备注信息
                        if let notes = item.cleanNotes {
                            Text(notes)
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary.opacity(0.75))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }

                        // 仅当允许时展示列表标签 (待办事项支持点击快速改清单)
                        if showListBadge && !item.listName.isEmpty {
                            if item.type == .reminder {
                                Menu {
                                    let lists = dataManager.activeReminderLists.isEmpty ? dataManager.allReminderLists : dataManager.activeReminderLists
                                    ForEach(lists, id: \.calendarIdentifier) { list in
                                        Button {
                                            dataManager.moveReminder(byID: item.id, toCalendarID: list.calendarIdentifier)
                                        } label: {
                                            HStack {
                                                if item.listID == list.calendarIdentifier {
                                                    Image(systemName: "checkmark")
                                                }
                                                Text(list.title)
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 3) {
                                        Text(item.listName)
                                            .font(.system(size: 9.5))
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 6.5))
                                            .opacity(0.5)
                                    }
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(item.listColor.opacity(0.10))
                                    .foregroundColor(item.listColor)
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                                }
                                .buttonStyle(.plain)
                                .fixedSize()
                                .help("点击更换清单")
                            } else {
                                Text(item.listName)
                                    .font(.system(size: 9.5))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(item.listColor.opacity(0.10))
                                    .foregroundColor(item.listColor)
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                            }
                        }
                    }
                }
            }
            .layoutPriority(0)

            Spacer(minLength: 4)

            // 快捷动作胶囊（悬停时展示快速排期、快速换清单与详情编辑）
            if !isCompact && !item.isCompleted {
                if isHovered || (item.priority > 0) {
                    HStack(spacing: 4) {
                        QuickActionPills(item: item, showDatePills: showDatePills && isHovered)

                        if isHovered {
                            if item.type == .reminder {
                                Menu {
                                    let lists = dataManager.activeReminderLists.isEmpty ? dataManager.allReminderLists : dataManager.activeReminderLists
                                    ForEach(lists, id: \.calendarIdentifier) { list in
                                        Button {
                                            dataManager.moveReminder(byID: item.id, toCalendarID: list.calendarIdentifier)
                                        } label: {
                                            HStack {
                                                if item.listID == list.calendarIdentifier {
                                                    Image(systemName: "checkmark")
                                                }
                                                Text(list.title)
                                            }
                                        }
                                    }
                                } label: {
                                    Image(systemName: "folder")
                                        .font(.system(size: 9.5))
                                        .foregroundColor(.secondary)
                                        .frame(width: 18, height: 18)
                                        .background(Color.primary.opacity(0.06))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .help("切换归属清单")
                                .fixedSize()
                            }

                            Button {
                                showingEditSheet = true
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 9.5))
                                    .foregroundColor(.secondary)
                                    .frame(width: 18, height: 18)
                                    .background(Color.primary.opacity(0.06))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help("直接编辑详情")
                        }
                    }
                }
            }
        }
        .padding(.vertical, isCompact ? 3 : (hasSubtitle ? 5 : 4))
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(
                    conflictMessage != nil ? Theme.rose.opacity(0.06) :
                    (isHovered ? Color.primary.opacity(0.04) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(
                    conflictMessage != nil ? Theme.rose.opacity(0.35) :
                    (isHovered ? Color.primary.opacity(0.06) : Color.clear),
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            showingEditSheet = true
        }
        .help("双击或点击铅笔编辑详情，右键查看更多操作")
        .contextMenu {
            Button {
                showingEditSheet = true
            } label: {
                Label("编辑详情", systemImage: "pencil")
            }

            if item.type == .reminder {
                Button {
                    dataManager.toggleReminderCompletion(item)
                } label: {
                    Label(item.isCompleted ? "标为未完成" : "标为已完成", systemImage: item.isCompleted ? "circle" : "checkmark.circle")
                }

                Menu("移至清单...") {
                    let lists = dataManager.activeReminderLists.isEmpty ? dataManager.allReminderLists : dataManager.activeReminderLists
                    ForEach(lists, id: \.calendarIdentifier) { list in
                        Button {
                            dataManager.moveReminder(byID: item.id, toCalendarID: list.calendarIdentifier)
                        } label: {
                            HStack {
                                if item.listID == list.calendarIdentifier {
                                    Image(systemName: "checkmark")
                                }
                                Text(list.title)
                            }
                        }
                    }
                }

                Menu("设置优先级") {
                    Button("无") { dataManager.setReminderPriority(item, priority: 0) }
                    Button("高 (!!!)") { dataManager.setReminderPriority(item, priority: 1) }
                    Button("中 (!!)") { dataManager.setReminderPriority(item, priority: 5) }
                    Button("低 (!)") { dataManager.setReminderPriority(item, priority: 9) }
                }

                Button {
                    dataManager.scheduleToToday(item)
                } label: {
                    Label("安排到今天", systemImage: "calendar.badge.clock")
                }

                Button {
                    dataManager.scheduleToTomorrow(item)
                } label: {
                    Label("安排到明天", systemImage: "calendar")
                }

                if !item.isUndated {
                    Button {
                        dataManager.unscheduleToBacklog(byID: item.id)
                    } label: {
                        Label("移入未排期待办池", systemImage: "tray.and.arrow.down")
                    }
                }
            }

            Divider()

            Button(role: .destructive) {
                dataManager.deleteItem(item)
            } label: {
                Label("删除事项", systemImage: "trash")
            }
        }
        .onHover { hovering in
            isHovered = hovering
        }
        .popover(isPresented: $showingEditSheet, arrowEdge: .trailing) {
            ItemEditSheet(item: item, defaultDate: item.startDate ?? Date())
        }
    }

    private func priorityBadge(_ priority: Int) -> String {
        switch priority {
        case 1...4: return "!!!"
        case 5: return "!!"
        case 6...9: return "!"
        default: return ""
        }
    }

    private func priorityColor(_ priority: Int) -> Color {
        switch priority {
        case 1...4: return Theme.rose
        case 5: return Theme.amber
        case 6...9: return Theme.accent
        default: return .secondary
        }
    }
}
