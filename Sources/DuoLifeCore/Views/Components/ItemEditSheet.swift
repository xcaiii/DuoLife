import SwiftUI
import EventKit

private enum RecurrenceEndKind: String, CaseIterable, Identifiable {
    case never
    case untilDate
    case occurrenceCount

    var id: String { rawValue }

    var title: String {
        switch self {
        case .never: return "永不结束"
        case .untilDate: return "指定日期"
        case .occurrenceCount: return "重复次数"
        }
    }
}

public struct ItemEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(CalendarDataManager.self) private var dataManager

    let existingItem: UnifiedItem?
    let defaultDate: Date

    // 基础表单状态
    @State private var itemType: ItemType = .reminder
    @State private var title: String = ""
    @State private var notes: String = ""
    @State private var hasDate: Bool = true
    @State private var isAllDay: Bool = true
    @State private var selectedDate: Date = Date()
    @State private var selectedEnd: Date
    @State private var priority: Int = 0
    @State private var selectedCalendarID: String = ""

    // 重复规则状态
    @State private var recurrencePreset: RecurrencePreset = .none
    @State private var customFrequency: RecurrenceFrequency = .daily
    @State private var customInterval: Int = 1
    @State private var customWeekdays: Set<RecurrenceWeekday> = []
    @State private var endKind: RecurrenceEndKind = .never
    @State private var recurrenceEndDate: Date = DateUtils.addMonths(1, to: Date())
    @State private var recurrenceEndCount: Int = 5
    @State private var preservedExternalRule: RecurrenceConfig? = nil
    @State private var eventSaveSpan: EventSaveSpan = .thisEvent

    // 位置与地理围栏状态
    @State private var locationQuery: String = ""
    @State private var resolvedLocation: ItemLocation? = nil
    @State private var locationProximity: LocationProximity = .enter
    @State private var locationRadius: Double = ItemLocation.defaultGeofenceRadius
    @State private var locationSearch = LocationSearchService()
    @State private var suppressNextLocationSearch: Bool = false

    // 生命周期控制
    @State private var isCancelled: Bool = false
    @State private var hasSaved: Bool = false
    @FocusState private var isTitleFocused: Bool

    private static let radiusOptions: [(label: String, meters: Double)] = [
        ("100 米", 100),
        ("200 米", 200),
        ("500 米", 500),
        ("1 公里", 1000)
    ]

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

            // 恢复重复规则
            if let rec = item.recurrence {
                if rec.isComplexExternalRule {
                    _preservedExternalRule = State(initialValue: rec)
                    _recurrencePreset = State(initialValue: .custom)
                } else {
                    _recurrencePreset = State(initialValue: rec.matchedPreset)
                    _customFrequency = State(initialValue: rec.frequency)
                    _customInterval = State(initialValue: max(1, rec.interval))
                    _customWeekdays = State(initialValue: rec.weekdays)
                    switch rec.endCondition {
                    case .never:
                        _endKind = State(initialValue: .never)
                    case .untilDate(let d):
                        _endKind = State(initialValue: .untilDate)
                        _recurrenceEndDate = State(initialValue: d)
                    case .occurrenceCount(let count):
                        _endKind = State(initialValue: .occurrenceCount)
                        _recurrenceEndCount = State(initialValue: max(1, count))
                    }
                }
            }

            // 恢复位置信息
            if let loc = item.location {
                _locationQuery = State(initialValue: loc.title)
                _resolvedLocation = State(initialValue: loc)
                if loc.proximity != .none {
                    _locationProximity = State(initialValue: loc.proximity)
                }
                if loc.radius > 0 {
                    _locationRadius = State(initialValue: Self.nearestRadiusOption(for: loc.radius))
                }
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

    private static func nearestRadiusOption(for meters: Double) -> Double {
        radiusOptions.min(by: { abs($0.meters - meters) < abs($1.meters - meters) })?.meters ?? ItemLocation.defaultGeofenceRadius
    }

    private var currentRecurrenceConfig: RecurrenceConfig? {
        if let preservedExternalRule {
            return preservedExternalRule
        }
        guard recurrencePreset != .none else { return nil }
        let endCondition: RecurrenceEndCondition
        switch endKind {
        case .never:
            endCondition = .never
        case .untilDate:
            endCondition = .untilDate(DateUtils.startOfDay(for: recurrenceEndDate))
        case .occurrenceCount:
            endCondition = .occurrenceCount(max(1, recurrenceEndCount))
        }

        if recurrencePreset == .custom {
            return RecurrenceConfig(
                frequency: customFrequency,
                interval: max(1, customInterval),
                weekdays: customFrequency == .weekly ? customWeekdays : [],
                endCondition: endCondition
            )
        }
        return RecurrenceConfig.fromPreset(recurrencePreset, endCondition: endCondition)
    }

    private var currentLocation: ItemLocation? {
        let trimmed = locationQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let resolved = resolvedLocation, resolved.title == trimmed {
            if itemType == .reminder {
                return ItemLocation(
                    title: trimmed,
                    latitude: resolved.latitude,
                    longitude: resolved.longitude,
                    radius: resolved.hasCoordinates ? locationRadius : 0,
                    proximity: resolved.hasCoordinates ? locationProximity : .none
                )
            } else {
                return ItemLocation(
                    title: trimmed,
                    latitude: resolved.latitude,
                    longitude: resolved.longitude,
                    radius: resolved.radius,
                    proximity: .none
                )
            }
        }
        return ItemLocation(title: trimmed, proximity: .none)
    }

    private var isLocationGeocoded: Bool {
        let trimmed = locationQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let resolved = resolvedLocation else { return false }
        return resolved.title == trimmed && resolved.hasCoordinates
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

                    // 重复规则卡片
                    recurrenceCard

                    // 位置与地理位置卡片
                    locationCard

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
                            if item.type == .event && item.isRecurring {
                                Menu {
                                    Button(role: .destructive) {
                                        isCancelled = true
                                        dataManager.deleteItem(item, span: .thisEvent)
                                        dismiss()
                                    } label: {
                                        Label("仅删除此日程", systemImage: "trash")
                                    }
                                    Button(role: .destructive) {
                                        isCancelled = true
                                        dataManager.deleteItem(item, span: .futureEvents)
                                        dismiss()
                                    } label: {
                                        Label("删除此日程及将来所有日程", systemImage: "trash.fill")
                                    }
                                } label: {
                                    Label("删除重复日程", systemImage: "trash")
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .foregroundColor(Theme.rose)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(Theme.rose.opacity(0.1))
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            } else {
                                Button(role: .destructive, action: {
                                    isCancelled = true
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
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(14)
            }
        }
        .frame(width: 410, height: 570)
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
            if recurrenceEndDate < new {
                recurrenceEndDate = DateUtils.addMonths(1, to: new)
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
        .onChange(of: hasDate) { _, newHasDate in
            if itemType == .reminder && !newHasDate {
                recurrencePreset = .none
                preservedExternalRule = nil
            }
        }
        .onChange(of: recurrencePreset) { _, newPreset in
            if newPreset != .custom {
                preservedExternalRule = nil
            }
            if itemType == .reminder && newPreset != .none && !hasDate {
                hasDate = true
            }
            if newPreset == .custom, let existing = existingItem?.recurrence, !existing.isComplexExternalRule {
                customFrequency = existing.frequency
                customInterval = max(1, existing.interval)
                customWeekdays = existing.weekdays
            }
        }
        .onChange(of: currentRecurrenceConfig) { _, newConfig in
            if let existing = existingItem, existing.type == .event, existing.isRecurring,
               newConfig != existing.recurrence {
                eventSaveSpan = .futureEvents
            }
        }
        .onChange(of: locationQuery) { _, newValue in
            if suppressNextLocationSearch {
                suppressNextLocationSearch = false
                return
            }
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if resolvedLocation?.title != trimmed {
                resolvedLocation = nil
            }
            locationSearch.updateQuery(trimmed)
        }
        .onDisappear {
            locationSearch.clearSuggestions()
            if !isCancelled && !hasSaved {
                let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    hasSaved = true
                    saveAction()
                }
            }
        }
    }

    // MARK: - 重复规则卡片

    @ViewBuilder
    private var recurrenceCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 4) {
                    Image(systemName: "repeat")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(currentRecurrenceConfig != nil ? Theme.accent : .secondary)
                    Text("重复")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundColor(.secondary)
                }

                Spacer()

                if let summary = currentRecurrenceConfig?.summaryText {
                    Text(summary)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.accent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Theme.accent.opacity(0.12))
                        .clipShape(Capsule())
                        .lineLimit(1)
                }
            }

            if preservedExternalRule != nil {
                HStack(spacing: 8) {
                    Text("当前使用系统高级重复规则（修改标题/备注将保留原样）")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("重设") {
                        preservedExternalRule = nil
                        recurrencePreset = .none
                        if existingItem?.type == .event {
                            eventSaveSpan = .futureEvents
                        }
                    }
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundColor(Theme.accent)
                    .buttonStyle(.plain)
                }
            } else {
                HStack(spacing: 8) {
                    Picker("重复频率", selection: $recurrencePreset) {
                        ForEach(RecurrencePreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 160)

                    Spacer()

                    if recurrencePreset != .none {
                        Picker("结束方式", selection: $endKind) {
                            ForEach(RecurrenceEndKind.allCases) { kind in
                                Text(kind.title).tag(kind)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 120)
                    }
                }

                // 自定义频率与间隔
                if recurrencePreset == .custom {
                    HStack(spacing: 8) {
                        Text("每")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)

                        Stepper(value: $customInterval, in: 1...99) {
                            Text("\(customInterval)")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .frame(minWidth: 20, alignment: .center)
                        }
                        .fixedSize()

                        Picker("", selection: $customFrequency) {
                            ForEach(RecurrenceFrequency.allCases) { freq in
                                Text(freq.unitTitle).tag(freq)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 68)

                        Spacer()
                    }

                    // 按周重复时的星期多选胶囊
                    if customFrequency == .weekly {
                        HStack(spacing: 4) {
                            ForEach(RecurrenceWeekday.allCases) { day in
                                let isSelected = customWeekdays.contains(day)
                                Button {
                                    if isSelected {
                                        customWeekdays.remove(day)
                                    } else {
                                        customWeekdays.insert(day)
                                    }
                                } label: {
                                    Text(day.shortTitle)
                                        .font(.system(size: 10.5, weight: isSelected ? .bold : .medium, design: .rounded))
                                        .frame(width: 26, height: 22)
                                        .background(isSelected ? Theme.accent : Theme.cardBackground)
                                        .foregroundColor(isSelected ? .white : .primary)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(isSelected ? Theme.accent : Theme.innerBorder, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                            Spacer()
                        }
                    }
                }

                // 结束条件详情
                if recurrencePreset != .none {
                    if endKind == .untilDate {
                        HStack(spacing: 8) {
                            Text("结束日期")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                            DatePicker(
                                "",
                                selection: $recurrenceEndDate,
                                in: DateUtils.startOfDay(for: selectedDate)...,
                                displayedComponents: [.date]
                            )
                            .labelsHidden()
                            .datePickerStyle(.compact)
                            Spacer()
                        }
                    } else if endKind == .occurrenceCount {
                        HStack(spacing: 8) {
                            Text("重复次数")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                            Stepper(value: $recurrenceEndCount, in: 1...999) {
                                Text("共 \(recurrenceEndCount) 次")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            }
                            .fixedSize()
                            Spacer()
                        }
                    }
                }
            }

            // 编辑已有重复日程时的生效范围选择
            if let existing = existingItem, existing.type == .event, existing.isRecurring {
                HStack(spacing: 8) {
                    Text("生效范围")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.secondary)
                    Picker("", selection: $eventSaveSpan) {
                        ForEach(EventSaveSpan.allCases) { span in
                            Text(span.title).tag(span)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 170)
                    Spacer()
                }
                .padding(.top, 2)
            }
        }
        .padding(10)
        .background(Theme.innerBackground)
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Theme.innerBorder, lineWidth: 1)
        )
    }

    // MARK: - 位置与地理位置卡片

    @ViewBuilder
    private var locationCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 4) {
                    Image(systemName: isLocationGeocoded ? "mappin.and.ellipse" : "location")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(isLocationGeocoded ? Theme.emerald : .secondary)
                    Text("位置")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundColor(.secondary)
                }

                if isLocationGeocoded {
                    Text("已定位")
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundColor(Theme.emerald)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Theme.emerald.opacity(0.14))
                        .clipShape(Capsule())
                }

                Spacer()

                if !locationQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("清除") {
                        suppressNextLocationSearch = true
                        locationQuery = ""
                        resolvedLocation = nil
                        locationSearch.clearSuggestions()
                    }
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundColor(.secondary)
                    .buttonStyle(.plain)
                }
            }

            // 地点搜索/输入框
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary.opacity(0.7))

                TextField(
                    itemType == .reminder ? "搜索地点（到达或离开时提醒）..." : "输入位置或搜索地图地点...",
                    text: $locationQuery
                )
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .onSubmit {
                    resolveTypedLocation()
                }

                if locationSearch.isResolving {
                    ProgressView()
                        .scaleEffect(0.55)
                        .frame(width: 14, height: 14)
                } else if !locationQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLocationGeocoded {
                    Button("定位") {
                        resolveTypedLocation()
                    }
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundColor(Theme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Theme.accent.opacity(0.12))
                    .clipShape(Capsule())
                    .buttonStyle(.plain)
                    .help("通过 Apple 地图解析经纬度以同步地理坐标")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Theme.cardBackground)
            .cornerRadius(7)
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(Theme.innerBorder, lineWidth: 1)
            )

            // MapKit 实时联想建议列表
            if !locationSearch.suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(locationSearch.suggestions.enumerated()), id: \.element.id) { index, suggestion in
                        Button {
                            selectSuggestion(suggestion)
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "mappin.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(Theme.accent.opacity(0.85))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(suggestion.title)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    if !suggestion.subtitle.isEmpty {
                                        Text(suggestion.subtitle)
                                            .font(.system(size: 9.5))
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 4)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if index < locationSearch.suggestions.count - 1 {
                            Rectangle()
                                .fill(Theme.innerBorder.opacity(0.5))
                                .frame(height: 0.5)
                                .padding(.leading, 26)
                        }
                    }
                }
                .background(Theme.cardBackground)
                .cornerRadius(7)
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(Theme.innerBorder, lineWidth: 1)
                )
            }

            if let err = locationSearch.lastErrorMessage {
                Text(err)
                    .font(.system(size: 10))
                    .foregroundColor(Theme.amber)
            }

            // 提醒事项地理围栏配置（到达/离开 + 半径）
            if itemType == .reminder {
                if isLocationGeocoded {
                    HStack(spacing: 8) {
                        Picker("", selection: $locationProximity) {
                            Text("到达时").tag(LocationProximity.enter)
                            Text("离开时").tag(LocationProximity.leave)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 136)

                        Spacer()

                        HStack(spacing: 4) {
                            Text("范围")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                            Picker("", selection: $locationRadius) {
                                ForEach(Self.radiusOptions, id: \.meters) { opt in
                                    Text(opt.label).tag(opt.meters)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 82)
                        }
                    }
                } else if !locationQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("从搜索建议中选择地点或点击「定位」，可同步为系统到达/离开地理围栏提醒")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(10)
        .background(Theme.innerBackground)
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Theme.innerBorder, lineWidth: 1)
        )
    }

    private func selectSuggestion(_ suggestion: LocationSuggestion) {
        let proximity: LocationProximity = itemType == .reminder ? locationProximity : .none
        let radius: Double = itemType == .reminder ? locationRadius : 0
        Task {
            if let loc = await locationSearch.resolve(suggestion, proximity: proximity, radius: radius) {
                suppressNextLocationSearch = true
                resolvedLocation = loc
                locationQuery = loc.title
            }
        }
    }

    private func resolveTypedLocation() {
        let trimmed = locationQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let proximity: LocationProximity = itemType == .reminder ? locationProximity : .none
        let radius: Double = itemType == .reminder ? locationRadius : 0
        Task {
            if let loc = await locationSearch.resolveQueryText(trimmed, proximity: proximity, radius: radius) {
                suppressNextLocationSearch = true
                resolvedLocation = loc
                locationQuery = loc.title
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
        let recurrence = currentRecurrenceConfig
        let location = currentLocation

        if let existing = existingItem {
            if existing.type == .reminder {
                dataManager.updateReminder(
                    id: existing.id,
                    title: trimmedTitle,
                    notes: notes.isEmpty ? nil : notes,
                    priority: priority,
                    dueDate: hasDate ? selectedDate : nil,
                    isAllDay: isAllDay,
                    calendarID: selectedCalendarID,
                    recurrence: hasDate ? recurrence : nil,
                    location: location
                )
            } else {
                dataManager.updateEvent(
                    item: existing,
                    title: trimmedTitle,
                    notes: notes.isEmpty ? nil : notes,
                    startDate: eventStart,
                    endDate: endDate,
                    isAllDay: isAllDay,
                    calendarID: selectedCalendarID,
                    recurrence: recurrence,
                    location: location,
                    span: eventSaveSpan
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
                    notes: notes.isEmpty ? nil : notes,
                    recurrence: hasDate ? recurrence : nil,
                    location: location
                )
            } else {
                dataManager.createEvent(
                    title: trimmedTitle,
                    startDate: eventStart,
                    endDate: endDate,
                    isAllDay: isAllDay,
                    calendarID: selectedCalendarID.isEmpty ? nil : selectedCalendarID,
                    notes: notes.isEmpty ? nil : notes,
                    recurrence: recurrence,
                    location: location
                )
            }
        }
    }
}
