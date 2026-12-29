import SwiftUI
import EventKit

public struct ItemEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(CalendarDataManager.self) private var dataManager

    let existingItem: UnifiedItem?
    let defaultDate: Date

    // 表单状态
    @State private var itemType: ItemType = .reminder
    @State private var title: String = ""
    @State private var notes: String = ""
    @State private var hasDate: Bool = true
    @State private var isAllDay: Bool = true
    @State private var selectedDate: Date = Date()
    @State private var selectedEnd: Date
    @State private var priority: Int = 0
    @State private var selectedCalendarID: String = ""
    @State private var isCancelled: Bool = false
    @State private var hasSaved: Bool = false
    @FocusState private var isTitleFocused: Bool

    public init(item: UnifiedItem? = nil, defaultDate: Date = Date(), defaultLastDay: Date? = nil) {
        let start = item?.startDate ?? defaultDate
        let end: Date
        if let item, item.type == .event, let savedEnd = item.endDate {
            end = item.isAllDay ? MonthDaySelection.lastDay(start: start, end: savedEnd) : savedEnd
        } else {
            end = defaultLastDay ?? start
        }
        _selectedEnd = State(initialValue: end)
        self.existingItem = item
        self.defaultDate = defaultDate

        if let item = item {
            _itemType = State(initialValue: item.type)
            _title = State(initialValue: item.title)
            _notes = State(initialValue: item.notes ?? "")
            _priority = State(initialValue: item.priority)
            _isAllDay = State(initialValue: item.isAllDay)
            _selectedCalendarID = State(initialValue: item.listID)
            if let start = item.startDate {
                _hasDate = State(initialValue: true)
                _selectedDate = State(initialValue: start)
            } else {
                _hasDate = State(initialValue: false)
                _selectedDate = State(initialValue: defaultDate)
            }
        } else {
            _itemType = State(initialValue: .event)
            _title = State(initialValue: "")
            _notes = State(initialValue: "")
            _priority = State(initialValue: 0)
            _hasDate = State(initialValue: true)
            _isAllDay = State(initialValue: true)
            _selectedDate = State(initialValue: defaultDate)
            _selectedCalendarID = State(initialValue: "")
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            // MARK: - 顶栏标题与操作
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(existingItem == nil ? "新建事项" : (existingItem?.type == .event ? "编辑日程" : "编辑待办"))
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                    Text(existingItem == nil ? "创建后直接同步至系统日历/提醒事项" : "修改将即时写回系统与 iCloud")
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundColor(.secondary)
                }

                Spacer()

                Button("取消 (ESC)") {
                    isCancelled = true
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .font(.system(size: 11, design: .rounded))
                .buttonStyle(.plain)
                .foregroundColor(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)

                Button("保存 (⌘S)") {
                    hasSaved = true
                    saveAction()
                    dismiss()
                }
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.secondary.opacity(0.2) : Theme.accent)
                .foregroundColor(.white)
                .clipShape(Capsule())
                .buttonStyle(.plain)
                .keyboardShortcut("s", modifiers: [.command])
                .keyboardShortcut(.defaultAction)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            Rectangle()
                .fill(Theme.innerBorder.opacity(0.6))
                .frame(height: 1)

            // MARK: - 可滚动表单区
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // 如果是新建，允许选择类型
                    if existingItem == nil {
                        HStack(spacing: 2) {
                            Button(action: {
                                withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) {
                                    itemType = .event
                                    if let defCal = dataManager.currentDefaultCalendar {
                                        self.selectedCalendarID = defCal.calendarIdentifier
                                    }
                                }
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "calendar")
                                    Text("日历日程")
                                    Text("⌘1")
                                        .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                                        .opacity(0.6)
                                }
                                .font(.system(size: 11, weight: itemType == .event ? .bold : .medium, design: .rounded))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(itemType == .event ? Theme.cardBackground : Color.clear)
                                .foregroundColor(itemType == .event ? .primary : .secondary)
                                .clipShape(Capsule())
                                .shadow(color: itemType == .event ? Color.black.opacity(0.08) : Color.clear, radius: 2)
                            }
                            .buttonStyle(.plain)
                            .help("切换为日历日程 (⌘1)")
                            .keyboardShortcut("1", modifiers: [.command])

                            Button(action: {
                                withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) {
                                    itemType = .reminder
                                    if let defRem = dataManager.currentDefaultReminderList {
                                        self.selectedCalendarID = defRem.calendarIdentifier
                                    }
                                }
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "checklist")
                                    Text("待办事项")
                                    Text("⌘2")
                                        .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                                        .opacity(0.6)
                                }
                                .font(.system(size: 11, weight: itemType == .reminder ? .bold : .medium, design: .rounded))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(itemType == .reminder ? Theme.cardBackground : Color.clear)
                                .foregroundColor(itemType == .reminder ? .primary : .secondary)
                                .clipShape(Capsule())
                                .shadow(color: itemType == .reminder ? Color.black.opacity(0.08) : Color.clear, radius: 2)
                            }
                            .buttonStyle(.plain)
                            .help("切换为待办事项 (⌘2)")
                            .keyboardShortcut("2", modifiers: [.command])
                        }
                        .padding(2)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(Capsule())
                    }

                    // 标题输入卡片
                    VStack(alignment: .leading, spacing: 4) {
                        Text("标题")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundColor(.secondary)

                        TextField("输入标题...", text: $title)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5, weight: .medium))
                            .focused($isTitleFocused)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Theme.innerBackground)
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(isTitleFocused ? Theme.accent.opacity(0.6) : Theme.innerBorder, lineWidth: 1)
                            )
                    }

                    // 所属列表或日历
                    VStack(alignment: .leading, spacing: 4) {
                        Text(itemType == .event ? "所属日历" : "目标列表")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundColor(.secondary)

                        HStack {
                            if itemType == .event {
                                Picker("", selection: $selectedCalendarID) {
                                    let activeCals = dataManager.activeCalendars
                                    let otherCals = dataManager.allCalendars.filter { dataManager.isExcluded(id: $0.calendarIdentifier) }

                                    Section("当前模式") {
                                        ForEach(activeCals, id: \.calendarIdentifier) { cal in
                                            HStack {
                                                Circle().fill(Color(cgColor: cal.cgColor)).frame(width: 8, height: 8)
                                                Text(cal.title)
                                            }.tag(cal.calendarIdentifier)
                                        }
                                    }

                                    if !otherCals.isEmpty {
                                        Section("其他日历") {
                                            ForEach(otherCals, id: \.calendarIdentifier) { cal in
                                                HStack {
                                                    Circle().fill(Color(cgColor: cal.cgColor)).frame(width: 8, height: 8)
                                                    Text(cal.title)
                                                }.tag(cal.calendarIdentifier)
                                            }
                                        }
                                    }
                                }
                                .labelsHidden()
                            } else {
                                Picker("", selection: $selectedCalendarID) {
                                    let activeLists = dataManager.activeReminderLists
                                    let otherLists = dataManager.allReminderLists.filter { dataManager.isExcluded(id: $0.calendarIdentifier) }

                                    Section("当前模式") {
                                        ForEach(activeLists, id: \.calendarIdentifier) { list in
                                            HStack {
                                                Circle().fill(Color(cgColor: list.cgColor)).frame(width: 8, height: 8)
                                                Text(list.title)
                                            }.tag(list.calendarIdentifier)
                                        }
                                    }

                                    if !otherLists.isEmpty {
                                        Section("其他列表") {
                                            ForEach(otherLists, id: \.calendarIdentifier) { list in
                                                HStack {
                                                    Circle().fill(Color(cgColor: list.cgColor)).frame(width: 8, height: 8)
                                                    Text(list.title)
                                                }.tag(list.calendarIdentifier)
                                            }
                                        }
                                    }
                                }
                                .labelsHidden()
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Theme.innerBackground)
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Theme.innerBorder, lineWidth: 1)
                        )
                    }

                    // 日期与时间排期卡片 (精炼紧凑设计)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("时间排期")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundColor(.secondary)
                            Spacer()
                            if itemType == .reminder {
                                Toggle("指定日期", isOn: $hasDate)
                                    .toggleStyle(.checkbox)
                                    .font(.system(size: 11, weight: .medium))
                            }
                        }

                        if hasDate || itemType == .event {
                            // 快捷时间药丸
                            HStack(spacing: 6) {
                                Button(action: {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        selectedDate = DateUtils.startOfDay(for: Date())
                                        hasDate = true
                                    }
                                }) {
                                    Text("今天")
                                        .font(.system(size: 11, weight: DateUtils.isToday(selectedDate) && hasDate ? .bold : .medium, design: .rounded))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 3.5)
                                        .background(DateUtils.isToday(selectedDate) && hasDate ? Theme.accent.opacity(0.15) : Theme.cardBackground)
                                        .foregroundColor(DateUtils.isToday(selectedDate) && hasDate ? Theme.accent : .primary)
                                        .clipShape(Capsule())
                                        .shadow(color: DateUtils.isToday(selectedDate) && hasDate ? Color.black.opacity(0.04) : Color.clear, radius: 1)
                                }
                                .buttonStyle(.plain)

                                Button(action: {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        selectedDate = DateUtils.startOfDay(for: DateUtils.addDays(1, to: Date()))
                                        hasDate = true
                                    }
                                }) {
                                    Text("明天")
                                        .font(.system(size: 11, weight: DateUtils.isTomorrow(selectedDate) && hasDate ? .bold : .medium, design: .rounded))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 3.5)
                                        .background(DateUtils.isTomorrow(selectedDate) && hasDate ? Theme.purple.opacity(0.15) : Theme.cardBackground)
                                        .foregroundColor(DateUtils.isTomorrow(selectedDate) && hasDate ? Theme.purple : .primary)
                                        .clipShape(Capsule())
                                        .shadow(color: DateUtils.isTomorrow(selectedDate) && hasDate ? Color.black.opacity(0.04) : Color.clear, radius: 1)
                                }
                                .buttonStyle(.plain)

                                Button(action: {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        selectedDate = DateUtils.startOfDay(for: DateUtils.addDays(2, to: Date()))
                                        hasDate = true
                                    }
                                }) {
                                    Text("后天")
                                        .font(.system(size: 11, weight: .medium, design: .rounded))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 3.5)
                                        .background(Theme.cardBackground)
                                        .foregroundColor(.primary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)

                                Spacer()
                            }

                            // 紧凑轻量的日期与时间选择行
                            HStack(spacing: 10) {
                                DatePicker(
                                    "",
                                    selection: $selectedDate,
                                    displayedComponents: [.date]
                                )
                                .labelsHidden()
                                .datePickerStyle(.compact)

                                Toggle("全天", isOn: $isAllDay)
                                    .toggleStyle(.checkbox)
                                    .font(.system(size: 11, weight: .medium))

                                if !isAllDay {
                                    DatePicker(
                                        "",
                                        selection: $selectedDate,
                                        displayedComponents: [.hourAndMinute]
                                    )
                                    .labelsHidden()
                                    .datePickerStyle(.compact)
                                }

                                Spacer()
                            }
                            if itemType == .event {
                                DatePicker(
                                    isAllDay ? "结束（含当天）" : "结束",
                                    selection: $selectedEnd,
                                    in: minimumEnd...,
                                    displayedComponents: isAllDay ? [.date] : [.date, .hourAndMinute]
                                )
                                .datePickerStyle(.compact)
                                .font(.system(size: 11))
                            }
                        } else {
                            HStack(spacing: 6) {
                                Image(systemName: "tray.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                                Text("无截止日期，保存后将自动归入左侧【待办池】")
                                    .font(.system(size: 11, design: .rounded))
                                    .foregroundColor(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .padding(10)
                    .background(Theme.innerBackground)
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Theme.innerBorder, lineWidth: 1)
                    )

                    // 待办优先级卡片
                    if itemType == .reminder {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("优先级")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundColor(.secondary)

                            Picker("", selection: $priority) {
                                Text("无").tag(0)
                                Text("低 (!)").tag(9)
                                Text("中 (!!)").tag(5)
                                Text("高 (!!!)").tag(1)
                            }
                            .pickerStyle(.segmented)
                        }
                        .padding(8)
                        .background(Theme.innerBackground)
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Theme.innerBorder, lineWidth: 1)
                        )
                    }

                    // 备注说明
                    VStack(alignment: .leading, spacing: 4) {
                        Text("备注说明 (选填)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundColor(.secondary)

                        TextField("添加备注详情...", text: $notes, axis: .vertical)
                            .lineLimit(2...4)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5))
                            .padding(8)
                            .background(Theme.innerBackground)
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Theme.innerBorder, lineWidth: 1)
                            )
                    }

                    // 删除按钮 (仅编辑已有项时显示)
                    if let item = existingItem {
                        HStack {
                            Spacer()
                            Button(role: .destructive, action: {
                                dataManager.deleteItem(item)
                                dismiss()
                            }) {
                                Label("删除此项", systemImage: "trash")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundColor(Theme.rose)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Theme.rose.opacity(0.1))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(14)
            }
        }
        .frame(width: 380, height: 490)
        .background(Theme.cardBackground)
        .onAppear {
            setupInitialValues()
            if existingItem == nil {
                isTitleFocused = true
            }
        }
        .onChange(of: selectedDate) { old, new in
            if isAllDay {
                let days = DateUtils.calendar.dateComponents([.day], from: DateUtils.startOfDay(for: old),
                                                              to: DateUtils.startOfDay(for: selectedEnd)).day ?? 0
                selectedEnd = DateUtils.addDays(max(0, days), to: DateUtils.startOfDay(for: new))
            } else {
                selectedEnd = new.addingTimeInterval(max(60, selectedEnd.timeIntervalSince(old)))
            }
        }
        .onChange(of: isAllDay) { _, allDay in
            if allDay {
                selectedEnd = MonthDaySelection.lastDay(start: selectedDate, end: selectedEnd)
            } else {
                let days = DateUtils.calendar.dateComponents([.day], from: DateUtils.startOfDay(for: selectedDate),
                                                              to: DateUtils.startOfDay(for: selectedEnd)).day ?? 0
                selectedEnd = DateUtils.addDays(max(0, days), to: selectedDate).addingTimeInterval(3600)
            }
        }
        .onDisappear {
            if !isCancelled && !hasSaved {
                let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    hasSaved = true
                    saveAction()
                }
            }
        }
    }

    private func setupInitialValues() {
        if let item = existingItem {
            self.itemType = item.type
            self.title = item.title
            self.notes = item.notes ?? ""
            self.priority = item.priority
            self.isAllDay = item.isAllDay
            self.selectedCalendarID = item.listID

            if let start = item.startDate {
                self.hasDate = true
                self.selectedDate = start
            } else {
                self.hasDate = false
                self.selectedDate = defaultDate
            }
        } else {
            self.itemType = .event
            self.title = ""
            self.notes = ""
            self.priority = 0
            self.hasDate = true
            self.isAllDay = true
            self.selectedDate = defaultDate

            if itemType == .event {
                if let defCal = dataManager.currentDefaultCalendar {
                    self.selectedCalendarID = defCal.calendarIdentifier
                }
            } else {
                if let defRem = dataManager.currentDefaultReminderList {
                    self.selectedCalendarID = defRem.calendarIdentifier
                }
            }
        }
    }

    private var minimumEnd: Date {
        isAllDay ? DateUtils.startOfDay(for: selectedDate) : selectedDate.addingTimeInterval(60)
    }

    private func saveAction() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        // 同步日历全局选中的日期，确保保存后界面聚焦在此日期
        if hasDate || itemType == .event {
            dataManager.selectDate(selectedDate)
        }

        let eventStart = isAllDay ? DateUtils.startOfDay(for: selectedDate) : selectedDate
        let endDate = isAllDay ? MonthDaySelection.exclusiveEnd(after: max(eventStart, selectedEnd))
                               : max(minimumEnd, selectedEnd)
        if let existing = existingItem {
            if existing.type == .reminder {
                dataManager.updateReminder(
                    id: existing.id,
                    title: trimmedTitle,
                    notes: notes.isEmpty ? nil : notes,
                    priority: priority,
                    dueDate: hasDate ? selectedDate : nil,
                    isAllDay: isAllDay,
                    calendarID: selectedCalendarID
                )
            } else {
                dataManager.updateEvent(
                    item: existing,
                    title: trimmedTitle,
                    notes: notes.isEmpty ? nil : notes,
                    startDate: eventStart,
                    endDate: endDate,
                    isAllDay: isAllDay,
                    calendarID: selectedCalendarID
                )
            }
        } else {
            if itemType == .reminder {
                dataManager.createReminder(
                    title: trimmedTitle,
                    dueDate: hasDate ? selectedDate : nil,
                    isAllDay: isAllDay,
                    priority: priority,
                    calendarID: selectedCalendarID.isEmpty ? nil : selectedCalendarID,
                    notes: notes.isEmpty ? nil : notes
                )
            } else {
                dataManager.createEvent(
                    title: trimmedTitle,
                    startDate: eventStart,
                    endDate: endDate,
                    isAllDay: isAllDay,
                    calendarID: selectedCalendarID.isEmpty ? nil : selectedCalendarID,
                    notes: notes.isEmpty ? nil : notes
                )
            }
        }
    }
}
