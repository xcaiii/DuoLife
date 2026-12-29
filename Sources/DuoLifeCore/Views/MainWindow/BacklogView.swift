import SwiftUI

public struct BacklogView: View {
    @Environment(CalendarDataManager.self) private var dataManager

    @State private var isDropTargeted: Bool = false
    @State private var hoveredGroupID: String? = nil

    public init() {}

    public var body: some View {
        let groupedItems = dataManager.backlogGroups

        VStack(spacing: 0) {
            // MARK: - 1. 待办池顶部标题栏
            HStack(alignment: .center) {
                HStack(spacing: 6) {
                    Text("待办池")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundColor(.primary)

                    Text("\(dataManager.backlogItems.count)")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(Capsule())
                }

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 6)

            // MARK: - 2. 隔离的免弹窗智能快速添加栏（打字不触发下方列表重绘）
            BacklogQuickAddBar()

            Rectangle()
                .fill(Theme.innerBorder.opacity(0.5))
                .frame(height: 1)

            // MARK: - 3. 预分组待办事项列表（无待办时自动隐藏空列表）
            if groupedItems.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "tray")
                        .font(.system(size: 26))
                        .foregroundColor(.secondary.opacity(0.5))
                    Text("待办池为空")
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundColor(.secondary)
                    Text("所有事项均已排期或完成，可直接在上方添加")
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundColor(.secondary.opacity(0.8))
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(groupedItems) { group in
                            let isTargeted = hoveredGroupID == group.id
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(group.color)
                                        .frame(width: 6.5, height: 6.5)
                                    Text(group.title)
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundColor(isTargeted ? group.color : .secondary)
                                    Text("\(group.items.count)")
                                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                        .foregroundColor(.secondary.opacity(0.8))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.primary.opacity(0.04))
                                        .clipShape(Capsule())
                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                                .padding(.top, 4)

                                ForEach(group.items) { item in
                                    ItemRowView(item: item, showListBadge: false, showDatePills: true)
                                        .draggable(item.id)
                                }
                            }
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(isTargeted ? group.color.opacity(0.05) : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(isTargeted ? group.color.opacity(0.7) : Color.clear, lineWidth: 1.5)
                            )
                            .dropDestination(for: String.self) { droppedIDs, _ in
                                guard let id = droppedIDs.first else { return false }
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                                    if group.id != "other" {
                                        dataManager.moveReminder(byID: id, toCalendarID: group.id)
                                        dataManager.unscheduleToBacklog(byID: id, toCalendarID: group.id)
                                    } else {
                                        dataManager.unscheduleToBacklog(byID: id)
                                    }
                                }
                                return true
                            } isTargeted: { targeted in
                                withAnimation(.easeInOut(duration: 0.12)) {
                                    if targeted {
                                        hoveredGroupID = group.id
                                    } else if hoveredGroupID == group.id {
                                        hoveredGroupID = nil
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
            }
        }
        .overlay(
            Group {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Theme.accent, lineWidth: 2)
                        .background(Theme.accent.opacity(0.06))
                        .overlay(
                            VStack {
                                Spacer()
                                HStack(spacing: 6) {
                                    Image(systemName: "tray.and.arrow.down.fill")
                                    Text("松手退回待办池")
                                }
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundColor(Theme.accent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Theme.cardBackground)
                                .clipShape(Capsule())
                                .shadow(color: Color.black.opacity(0.12), radius: 4, y: 2)
                                .padding(.bottom, 16)
                            }
                        )
                }
            }
        )
        .dropDestination(for: String.self) { droppedIDs, _ in
            guard let id = droppedIDs.first else { return false }
            withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                dataManager.unscheduleToBacklog(byID: id)
            }
            return true
        } isTargeted: { targeted in
            withAnimation(.easeInOut(duration: 0.15)) {
                isDropTargeted = targeted
            }
        }
    }
}

// MARK: - 独立快速添加输入栏（每次击键仅解析 1 次 NLP，与待办列表渲染彻底解耦）

private struct BacklogQuickAddBar: View {
    @Environment(CalendarDataManager.self) private var dataManager

    @State private var quickAddText: String = ""
    @State private var parsedNLP: ParsedNaturalLanguageItem? = nil
    @State private var selectedListID: String = ""
    @FocusState private var isQuickAddFocused: Bool

    private var currentSelectedListName: String {
        let activeLists = dataManager.activeReminderLists
        let pool = activeLists.isEmpty ? dataManager.allReminderLists : activeLists
        if let list = pool.first(where: { $0.calendarIdentifier == selectedListID }) {
            return list.title
        }
        if let defID = dataManager.defaultReminderListID(for: dataManager.currentMode),
           let list = pool.first(where: { $0.calendarIdentifier == defID }) {
            return list.title
        }
        return pool.first?.title ?? "默认列表"
    }

    private var currentSelectedListColor: Color {
        let activeLists = dataManager.activeReminderLists
        let pool = activeLists.isEmpty ? dataManager.allReminderLists : activeLists
        if let list = pool.first(where: { $0.calendarIdentifier == selectedListID }) {
            return Color(cgColor: list.cgColor)
        }
        if let defID = dataManager.defaultReminderListID(for: dataManager.currentMode),
           let list = pool.first(where: { $0.calendarIdentifier == defID }) {
            return Color(cgColor: list.cgColor)
        }
        return Theme.accent
    }

    var body: some View {
        let showBadge = parsedNLP.map { $0.hasDate || $0.priority > 0 } ?? false

        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill")
                    .foregroundColor(currentSelectedListColor)
                    .font(.system(size: 13))

                TextField("添加待办 (回车完成，支持智能识别)", text: $quickAddText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .focused($isQuickAddFocused)
                    .onSubmit {
                        submitQuickAdd()
                    }

                let activeLists = dataManager.activeReminderLists
                let availableLists = activeLists.isEmpty ? dataManager.allReminderLists : activeLists
                if !availableLists.isEmpty {
                    Menu {
                        ForEach(availableLists, id: \.calendarIdentifier) { list in
                            Button(action: {
                                selectedListID = list.calendarIdentifier
                                FilterPreferences.saveLastSelectedListID(list.calendarIdentifier, for: dataManager.currentMode)
                            }) {
                                HStack {
                                    Circle().fill(Color(cgColor: list.cgColor))
                                    Text(list.title)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Circle()
                                .fill(currentSelectedListColor)
                                .frame(width: 6, height: 6)
                            Text(currentSelectedListName)
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.05))
                        .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .background(Theme.innerBackground)
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(isQuickAddFocused ? Theme.accent.opacity(0.6) : Theme.innerBorder, lineWidth: 1)
            )
            .cornerRadius(7)
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, showBadge ? 4 : 8)

            if showBadge, let nlp = parsedNLP {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 9.5))
                        .foregroundColor(Theme.accent)
                    Text(nlp.hasDate ? "智能排期：\(nlp.displayBadgeText ?? "")" : "识别属性：\(nlp.displayBadgeText ?? "")")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundColor(Theme.accent)
                    Spacer()
                    Text("回车直接排期")
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Theme.accent.opacity(0.10))
                .cornerRadius(6)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            }
        }
        .onChange(of: quickAddText) { _, newValue in
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            parsedNLP = trimmed.isEmpty ? nil : NaturalLanguageParser.shared.parse(trimmed)
        }
        .onAppear {
            syncSelectedList()
        }
        .onChange(of: dataManager.currentMode) { _, _ in
            syncSelectedList()
        }
    }

    private func syncSelectedList() {
        let active = dataManager.activeReminderLists
        let pool = active.isEmpty ? dataManager.allReminderLists : active
        let poolIDs = Set(pool.map { $0.calendarIdentifier })

        if let last = FilterPreferences.loadLastSelectedListID(for: dataManager.currentMode),
           poolIDs.contains(last) {
            selectedListID = last
            return
        }
        if let defID = dataManager.defaultReminderListID(for: dataManager.currentMode),
           poolIDs.contains(defID) {
            selectedListID = defID
            return
        }
        if let first = pool.first?.calendarIdentifier {
            selectedListID = first
        }
    }

    private func submitQuickAdd() {
        let text = quickAddText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        let nlp = parsedNLP ?? NaturalLanguageParser.shared.parse(text)
        let active = dataManager.activeReminderLists
        let pool = active.isEmpty ? dataManager.allReminderLists : active

        let targetList: String?
        if !selectedListID.isEmpty && pool.contains(where: { $0.calendarIdentifier == selectedListID }) {
            targetList = selectedListID
        } else {
            targetList = dataManager.defaultReminderListID(for: dataManager.currentMode) ?? pool.first?.calendarIdentifier
        }

        dataManager.createReminder(
            title: nlp.cleanTitle,
            dueDate: nlp.parsedDate,
            isAllDay: !nlp.hasSpecificTime,
            priority: nlp.priority,
            calendarID: targetList,
            notes: nil
        )
        quickAddText = ""
        parsedNLP = nil
    }
}
