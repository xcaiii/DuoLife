import Foundation
@preconcurrency import EventKit
import SwiftUI
import AppKit
import Observation

// MARK: - 内部并发与缓存辅助类型

private struct YearMonthKey: Hashable, Sendable {
    let year: Int
    let month: Int

    init(date: Date, calendar: Calendar = DateUtils.calendar) {
        let comps = calendar.dateComponents([.year, .month], from: date)
        self.year = comps.year ?? 0
        self.month = comps.month ?? 0
    }
}

private struct CalendarStyle: Sendable {
    let color: Color
    let isLight: Bool

    static func from(cgColor: CGColor) -> CalendarStyle {
        let swiftColor = Color(cgColor: cgColor)
        let isLight: Bool
        if let nsColor = NSColor(cgColor: cgColor)?.usingColorSpace(.deviceRGB) {
            let luminance = 0.299 * nsColor.redComponent + 0.587 * nsColor.greenComponent + 0.114 * nsColor.blueComponent
            isLight = luminance > 0.68
        } else {
            isLight = false
        }
        return CalendarStyle(color: swiftColor, isLight: isLight)
    }
}

private struct CachedMonthRawData: Sendable {
    var events: [UnifiedItem]
    var completedReminders: [UnifiedItem]
}

private struct SendableCalendars: @unchecked Sendable {
    let value: [EKCalendar]
}

/// 后台非 MainActor 并发查询与转换执行器：在后台线程完成 EventKit XPC 与 UnifiedItem 纯值映射，0ms 阻塞主线程
private struct StoreBackgroundFetcher: @unchecked Sendable {
    let store: EKEventStore

    func fetchEvents(
        start: Date,
        end: Date,
        calendars: SendableCalendars,
        styles: [String: CalendarStyle]
    ) async -> [UnifiedItem] {
        guard !calendars.value.isEmpty else { return [] }
        return await Task.detached(priority: .userInitiated) {
            let pred = store.predicateForEvents(withStart: start, end: end, calendars: calendars.value)
            let events = store.events(matching: pred)
            var result: [UnifiedItem] = []
            result.reserveCapacity(events.count)
            for event in events {
                result.append(Self.convertEvent(event, styles: styles))
            }
            return result
        }.value
    }

    func fetchIncompleteReminders(
        calendars: SendableCalendars,
        styles: [String: CalendarStyle]
    ) async -> [UnifiedItem] {
        guard !calendars.value.isEmpty else { return [] }
        let pred = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: calendars.value)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: pred) { reminders in
                let cal = DateUtils.calendar
                let list = reminders ?? []
                var items: [UnifiedItem] = []
                items.reserveCapacity(list.count)
                for r in list where !r.isCompleted {
                    items.append(Self.convertReminder(r, calendar: cal, styles: styles))
                }
                continuation.resume(returning: items)
            }
        }
    }

    func fetchCompletedReminders(
        start: Date,
        end: Date,
        calendars: SendableCalendars,
        styles: [String: CalendarStyle]
    ) async -> [UnifiedItem] {
        guard !calendars.value.isEmpty else { return [] }
        let pred = store.predicateForCompletedReminders(withCompletionDateStarting: start, ending: end, calendars: calendars.value)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: pred) { reminders in
                let cal = DateUtils.calendar
                let list = reminders ?? []
                var items: [UnifiedItem] = []
                items.reserveCapacity(list.count)
                for r in list {
                    items.append(Self.convertReminder(r, calendar: cal, styles: styles))
                }
                continuation.resume(returning: items)
            }
        }
    }

    static func convertEvent(_ event: EKEvent, styles: [String: CalendarStyle]) -> UnifiedItem {
        let calID = event.calendar.calendarIdentifier
        let style = styles[calID] ?? CalendarStyle.from(cgColor: event.calendar.cgColor)
        let recurrence = event.recurrenceRules?.first.map { RecurrenceConfig(ekRule: $0) }
        let location = ItemLocation.from(event: event)
        return UnifiedItem(
            id: event.calendarItemIdentifier,
            eventIdentifier: event.eventIdentifier,
            title: event.title ?? "无标题日程",
            type: .event,
            startDate: event.startDate,
            endDate: event.endDate,
            isAllDay: event.isAllDay,
            isCompleted: false,
            priority: 0,
            listID: calID,
            listName: event.calendar.title,
            listColor: style.color,
            isLightColor: style.isLight,
            isRecurring: event.hasRecurrenceRules || recurrence != nil,
            recurrence: recurrence,
            location: location,
            notes: event.notes
        )
    }

    static func convertReminder(_ reminder: EKReminder, calendar cal: Calendar, styles: [String: CalendarStyle]) -> UnifiedItem {
        let calID = reminder.calendar.calendarIdentifier
        let style = styles[calID] ?? CalendarStyle.from(cgColor: reminder.calendar.cgColor)
        let dueDate: Date?
        if let comps = reminder.dueDateComponents {
            var c = comps
            c.calendar = cal
            if c.timeZone == nil {
                c.timeZone = cal.timeZone
            }
            dueDate = c.date ?? comps.date
        } else {
            dueDate = nil
        }

        let recurrence = reminder.recurrenceRules?.first.map { RecurrenceConfig(ekRule: $0) }
        let location = ItemLocation.from(reminder: reminder)

        return UnifiedItem(
            id: reminder.calendarItemIdentifier,
            eventIdentifier: nil,
            title: reminder.title.isEmpty ? "无标题待办" : reminder.title,
            type: .reminder,
            startDate: dueDate,
            endDate: nil,
            isAllDay: reminder.dueDateComponents?.hour == nil,
            isCompleted: reminder.isCompleted,
            priority: reminder.priority,
            listID: calID,
            listName: reminder.calendar.title,
            listColor: style.color,
            isLightColor: style.isLight,
            isRecurring: reminder.hasRecurrenceRules || recurrence != nil,
            recurrence: recurrence,
            location: location,
            notes: reminder.notes
        )
    }
}

@MainActor
@Observable
public final class CalendarDataManager {
    public static let shared = CalendarDataManager()

    public private(set) var eventStore = EKEventStore()
    public var hasCalendarAccess: Bool = false
    public var hasReminderAccess: Bool = false
    public var isAuthorized: Bool { hasCalendarAccess && hasReminderAccess }

    /// 供测试与性能验收验证 EventKit 实际拉取次数
    public private(set) var totalEventKitFetchCount: Int = 0

    // MARK: - 日期选择状态 (Observable)
    public var selectedDate: Date = DateUtils.startOfDay(for: Date()) {
        didSet {
            let start = DateUtils.startOfDay(for: selectedDate)
            if selectedDate != start {
                selectedDate = start
            }
            self.agendaItems = self.items(for: selectedDate)
            self.updateConflicts(for: selectedDate)
        }
    }
    public var displayedMonth: Date = DateUtils.startOfMonth(for: Date())
    /// 仅由显式按钮导航 / 搜索跳转发出的滚动定位请求，彻底避免与手势滚动回写打架
    public private(set) var scrollRequestID: UUID? = nil
    public private(set) var scrollTargetWeek: Date? = nil

    public func selectDate(_ date: Date, scrollIfNeeded: Bool = false) {
        let start = DateUtils.startOfDay(for: date)
        if self.selectedDate != start {
            self.selectedDate = start
        }

        let targetMonth = DateUtils.startOfMonth(for: start)
        let isSameMonth = DateUtils.calendar.isDate(start, equalTo: displayedMonth, toGranularity: .month)
        if scrollIfNeeded {
            navigateToMonth(targetMonth, targetWeekStart: DateUtils.startOfWeek(for: start))
        } else if !isSameMonth {
            syncDisplayedMonthFromScroll(targetMonth)
        }
    }

    /// 显式切月入口（< / > / 今天 / 搜索跳转）：命中缓存时 0-IPC 瞬切并驱动月历平滑滑行
    public func navigateToMonth(_ targetDate: Date, targetWeekStart: Date? = nil) {
        let targetMonth = DateUtils.startOfMonth(for: targetDate)
        self.displayedMonth = targetMonth
        self.scrollTargetWeek = targetWeekStart ?? DateUtils.firstWeekStartOfMonth(for: targetMonth)
        self.scrollRequestID = UUID()

        guard isAuthorized else { return }

        let key = YearMonthKey(date: targetMonth)
        if rawMonthCache[key] != nil && hasLoadedIncompleteReminders {
            touchMonthCacheKey(key)
            prefetchAdjacentMonths(around: targetMonth)
        } else {
            Task { await fetchMonthOnly(for: targetMonth) }
        }
    }

    /// 连续滚动过程中静默同步焦点月并按需预取前后月份（绝不触发反向滚动定位，也不重算未变更周）
    public func syncDisplayedMonthFromScroll(_ visibleMonthDate: Date) {
        let targetMonth = DateUtils.startOfMonth(for: visibleMonthDate)
        if !DateUtils.calendar.isDate(targetMonth, equalTo: displayedMonth, toGranularity: .month) {
            self.displayedMonth = targetMonth
        }

        guard isAuthorized else { return }

        let key = YearMonthKey(date: targetMonth)
        if rawMonthCache[key] != nil && hasLoadedIncompleteReminders {
            touchMonthCacheKey(key)
            prefetchAdjacentMonths(around: targetMonth)
        } else {
            Task { await fetchMonthOnly(for: targetMonth) }
        }
    }

    // MARK: - 模式与筛选
    public var currentMode: AppMode = .work
    public var allCalendars: [EKCalendar] = []
    public var allReminderLists: [EKCalendar] = []
    public var excludedCalendarIDs: Set<String> = []

    public var activeCalendars: [EKCalendar] {
        allCalendars.filter { !excludedCalendarIDs.contains($0.calendarIdentifier) }
    }

    public var activeReminderLists: [EKCalendar] {
        allReminderLists.filter { !excludedCalendarIDs.contains($0.calendarIdentifier) }
    }

    // MARK: - 模式独立默认目标设置 (Observable 状态存储，确保 UI 即时响应)
    public var workDefaultReminderListID: String? = FilterPreferences.loadDefaultReminderListID(for: .work)
    public var lifeDefaultReminderListID: String? = FilterPreferences.loadDefaultReminderListID(for: .life)
    public var workDefaultCalendarID: String? = FilterPreferences.loadDefaultCalendarID(for: .work)
    public var lifeDefaultCalendarID: String? = FilterPreferences.loadDefaultCalendarID(for: .life)

    public func defaultReminderListID(for mode: AppMode) -> String? {
        mode == .work ? workDefaultReminderListID : lifeDefaultReminderListID
    }

    public func defaultCalendarID(for mode: AppMode) -> String? {
        mode == .work ? workDefaultCalendarID : lifeDefaultCalendarID
    }

    public var defaultReminderListID: String? {
        defaultReminderListID(for: currentMode)
    }

    public var defaultCalendarID: String? {
        defaultCalendarID(for: currentMode)
    }

    public func setDefaultReminderList(id: String?, for mode: AppMode? = nil) {
        let targetMode = mode ?? currentMode
        if targetMode == .work {
            workDefaultReminderListID = id
        } else {
            lifeDefaultReminderListID = id
        }
        FilterPreferences.saveDefaultReminderListID(id, for: targetMode)
        if let id = id {
            setCalendarExcluded(id: id, excluded: false, for: targetMode)
        }
    }

    public func setDefaultCalendar(id: String?, for mode: AppMode? = nil) {
        let targetMode = mode ?? currentMode
        if targetMode == .work {
            workDefaultCalendarID = id
        } else {
            lifeDefaultCalendarID = id
        }
        FilterPreferences.saveDefaultCalendarID(id, for: targetMode)
        if let id = id {
            setCalendarExcluded(id: id, excluded: false, for: targetMode)
        }
    }

    public var currentDefaultReminderList: EKCalendar? {
        if let customID = defaultReminderListID,
           let found = allReminderLists.first(where: { $0.calendarIdentifier == customID }) {
            return found
        }
        return activeReminderLists.first ?? allReminderLists.first ?? eventStore.defaultCalendarForNewReminders()
    }

    public var currentDefaultCalendar: EKCalendar? {
        if let customID = defaultCalendarID,
           let found = allCalendars.first(where: { $0.calendarIdentifier == customID }) {
            return found
        }
        return activeCalendars.first ?? allCalendars.first ?? eventStore.defaultCalendarForNewEvents
    }

    // MARK: - 视图投影数据（单一事实源）
    public var agendaItems: [UnifiedItem] = []
    public var completedItemsByDate: [Date: [UnifiedItem]] = [:]
    public var overdueItems: [UnifiedItem] = []
    public var backlogItems: [UnifiedItem] = []
    public var backlogGroups: [BacklogListGroup] = []
    /// 当前模式下全部可见未完成待办（供看板 0-IPC 派生「按进度 / 按清单」列）
    public var allActiveIncompleteReminders: [UnifiedItem] = []
    /// 当前模式下近期已完成的可见待办（供看板「已完成」列展示与拖拽恢复）
    public var recentCompletedReminders: [UnifiedItem] = []
    public var monthItemsByDate: [Date: [UnifiedItem]] = [:]
    public var monthGridSnapshot: MonthGridSnapshot = .empty
    /// 周快照数据版本号：仅在实际日程/待办数据变动时递增，避免滚动更新焦点月导致整屏重算
    public private(set) var weekDataRevision: Int = 0
    public var conflictingEventIDs: [String: String] = [:]

    public func conflictMessage(for itemID: String) -> String? {
        conflictingEventIDs[itemID]
    }

    // MARK: - 全量内存原始快照（未过滤，支撑 0-IPC 切模式/改过滤/切月与按周缓存）
    private var calendarStyleCache: [String: CalendarStyle] = [:]
    private var rawIncompleteReminders: [UnifiedItem] = []
    private var hasLoadedIncompleteReminders: Bool = false
    private var rawMonthCache: [YearMonthKey: CachedMonthRawData] = [:]
    private var monthCacheOrder: [YearMonthKey] = []
    private let maxCachedMonths = 36
    private var inFlightMonths: Set<YearMonthKey> = []

    /// 按周一 00:00 缓存单周布局快照（标记 @ObservationIgnored 防止 body 读取缓存触发重绘循环）
    @ObservationIgnored
    private var weekSnapshotCache: [Date: MonthWeekSnapshot] = [:]

    /// O(1) 读取或按需构建单周布局快照，支撑 120Hz 虚拟无限滚动
    public func weekSnapshot(for weekStart: Date) -> MonthWeekSnapshot {
        let key = DateUtils.startOfWeek(for: weekStart)
        if let cached = weekSnapshotCache[key] {
            return cached
        }
        let built = MonthGridSnapshot.buildWeek(
            startingAt: key,
            focusMonth: displayedMonth,
            monthItemsByDate: monthItemsByDate
        )
        if weekSnapshotCache.count > 160 {
            weekSnapshotCache.removeAll(keepingCapacity: true)
        }
        weekSnapshotCache[key] = built
        return built
    }

    // 加载状态、防抖与自写静默窗口
    public var isLoading: Bool = false
    private var reloadTask: Task<Void, Never>?
    private var prefetchTask: Task<Void, Never>?
    private var hasPerformedInitialFetch: Bool = false
    private var selfWriteSuppressUntil: ContinuousClock.Instant?

    // 常驻全局搜索索引（打开搜索预热一次，后续击键 0-IPC / ~0.12ms）
    public private(set) var totalSearchCorpusFetchCount: Int = 0
    private var cachedSearchIndex: GlobalSearchIndex?
    private var isSearchIndexDirty: Bool = true
    private var searchIndexBuildTask: Task<GlobalSearchIndex, Never>?

    private init() {
        let savedMode = FilterPreferences.loadCurrentMode()
        self.currentMode = savedMode
        self.excludedCalendarIDs = FilterPreferences.loadExcludedIDs(for: savedMode)
        self.monthGridSnapshot = MonthGridSnapshot.build(for: displayedMonth, monthItemsByDate: [:])
        setupNotificationObserver()
        checkCurrentAuthorization()
    }

    // MARK: - 权限请求

    public func requestAccess() async {
        if #available(macOS 14.0, *) {
            let calGranted = (try? await eventStore.requestFullAccessToEvents()) ?? false
            let remGranted = (try? await eventStore.requestFullAccessToReminders()) ?? false
            self.hasCalendarAccess = calGranted
            self.hasReminderAccess = remGranted
        } else {
            let calGranted = (try? await eventStore.requestAccess(to: .event)) ?? false
            let remGranted = (try? await eventStore.requestAccess(to: .reminder)) ?? false
            self.hasCalendarAccess = calGranted
            self.hasReminderAccess = remGranted
        }

        refreshCalendarSources()
        hasPerformedInitialFetch = true
        await fetchAllData()
    }

    public func checkCurrentAuthorization() {
        let wasAuthorized = isAuthorized
        let eventStatus = EKEventStore.authorizationStatus(for: .event)
        let reminderStatus = EKEventStore.authorizationStatus(for: .reminder)

        if #available(macOS 14.0, *) {
            self.hasCalendarAccess = (eventStatus == .fullAccess)
            self.hasReminderAccess = (reminderStatus == .fullAccess)
        } else {
            self.hasCalendarAccess = (eventStatus == .authorized)
            self.hasReminderAccess = (reminderStatus == .authorized)
        }

        // 防止 init() 与 MainView.onAppear 重复触发首屏双倍拉取
        if isAuthorized && (!hasPerformedInitialFetch || !wasAuthorized) {
            hasPerformedInitialFetch = true
            refreshCalendarSources()
            Task {
                await fetchAllData()
            }
        }
    }

    // MARK: - 数据源刷新

    public func refreshCalendarSources() {
        self.allCalendars = eventStore.calendars(for: .event).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let rawReminders = eventStore.calendars(for: .reminder)
        let savedOrder = FilterPreferences.loadReminderListOrder()
        if !savedOrder.isEmpty {
            let orderMap = Dictionary(uniqueKeysWithValues: savedOrder.enumerated().map { ($1, $0) })
            self.allReminderLists = rawReminders.sorted { a, b in
                let indexA = orderMap[a.calendarIdentifier] ?? (Int.max - 1000)
                let indexB = orderMap[b.calendarIdentifier] ?? (Int.max - 1000)
                if indexA != indexB {
                    return indexA < indexB
                }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
        } else {
            self.allReminderLists = rawReminders.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }

        var styles: [String: CalendarStyle] = Dictionary(minimumCapacity: allCalendars.count + allReminderLists.count)
        for cal in allCalendars {
            styles[cal.calendarIdentifier] = CalendarStyle.from(cgColor: cal.cgColor)
        }
        for list in allReminderLists {
            styles[list.calendarIdentifier] = CalendarStyle.from(cgColor: list.cgColor)
        }
        self.calendarStyleCache = styles
    }

    public func moveReminderList(fromIndex: Int, toIndex: Int) {
        guard fromIndex >= 0, fromIndex < allReminderLists.count,
              toIndex >= 0, toIndex < allReminderLists.count,
              fromIndex != toIndex else { return }
        let moved = allReminderLists.remove(at: fromIndex)
        allReminderLists.insert(moved, at: toIndex)
        let newOrder = allReminderLists.map { $0.calendarIdentifier }
        FilterPreferences.saveReminderListOrder(newOrder)
        rebuildBacklogGroups()
    }

    // MARK: - 模式与筛选管理（纯内存 0-IPC 瞬时投影）

    public func switchMode(to mode: AppMode) {
        guard mode != currentMode else { return }
        FilterPreferences.saveExcludedIDs(excludedCalendarIDs, for: currentMode)
        currentMode = mode
        FilterPreferences.saveCurrentMode(mode)
        excludedCalendarIDs = FilterPreferences.loadExcludedIDs(for: mode)
        applyFilterChangeImmediately()
    }

    public func toggleCalendarExclusion(id: String, for mode: AppMode? = nil) {
        let targetMode = mode ?? currentMode
        if targetMode == currentMode {
            if excludedCalendarIDs.contains(id) {
                excludedCalendarIDs.remove(id)
            } else {
                excludedCalendarIDs.insert(id)
            }
            FilterPreferences.saveExcludedIDs(excludedCalendarIDs, for: targetMode)
            applyFilterChangeImmediately()
        } else {
            var targetExcluded = FilterPreferences.loadExcludedIDs(for: targetMode)
            if targetExcluded.contains(id) {
                targetExcluded.remove(id)
            } else {
                targetExcluded.insert(id)
            }
            FilterPreferences.saveExcludedIDs(targetExcluded, for: targetMode)
        }
    }

    public func setCalendarExcluded(id: String, excluded: Bool, for mode: AppMode? = nil) {
        let targetMode = mode ?? currentMode
        if targetMode == currentMode {
            if excluded {
                excludedCalendarIDs.insert(id)
            } else {
                excludedCalendarIDs.remove(id)
            }
            FilterPreferences.saveExcludedIDs(excludedCalendarIDs, for: targetMode)
            applyFilterChangeImmediately()
        } else {
            var targetExcluded = FilterPreferences.loadExcludedIDs(for: targetMode)
            if excluded {
                targetExcluded.insert(id)
            } else {
                targetExcluded.remove(id)
            }
            FilterPreferences.saveExcludedIDs(targetExcluded, for: targetMode)
        }
    }

    public func setAllIncluded(isReminder: Bool, includeAll: Bool, for mode: AppMode? = nil) {
        let targetMode = mode ?? currentMode
        var targetExcluded = (targetMode == currentMode) ? excludedCalendarIDs : FilterPreferences.loadExcludedIDs(for: targetMode)
        let items = isReminder ? allReminderLists : allCalendars
        let itemIDs = Set(items.map { $0.calendarIdentifier })

        if includeAll {
            targetExcluded.subtract(itemIDs)
        } else {
            targetExcluded.formUnion(itemIDs)
        }

        FilterPreferences.saveExcludedIDs(targetExcluded, for: targetMode)
        if targetMode == currentMode {
            excludedCalendarIDs = targetExcluded
            applyFilterChangeImmediately()
        }
    }

    public func isExcluded(id: String, for mode: AppMode? = nil) -> Bool {
        let targetMode = mode ?? currentMode
        if targetMode == currentMode {
            return excludedCalendarIDs.contains(id)
        } else {
            let targetExcluded = FilterPreferences.loadExcludedIDs(for: targetMode)
            return targetExcluded.contains(id)
        }
    }

    private func applyFilterChangeImmediately() {
        let key = YearMonthKey(date: displayedMonth)
        if hasLoadedIncompleteReminders && rawMonthCache[key] != nil {
            rebuildProjectedState()
        } else if isAuthorized {
            Task { await fetchAllData() }
        }
    }

    // MARK: - 测试注入快照入口（便于无 TCC 环境下直接验证 0-IPC 投影与月历构建）

    public func loadSnapshotForTesting(
        displayedMonth: Date,
        events: [UnifiedItem],
        incompleteReminders: [UnifiedItem],
        completedReminders: [UnifiedItem] = []
    ) {
        let monthStart = DateUtils.startOfMonth(for: displayedMonth)
        self.displayedMonth = monthStart
        let key = YearMonthKey(date: monthStart)
        self.rawIncompleteReminders = incompleteReminders
        self.hasLoadedIncompleteReminders = true
        storeMonthCache(CachedMonthRawData(events: events, completedReminders: completedReminders), for: key)
        rebuildProjectedState()
    }

    // MARK: - 后台并发拉取管道（全量缓存 + 单月增量 + 相邻月预取）

    public func forceRefreshFromSystem() async {
        guard isAuthorized else { return }
        isLoading = true
        defer { isLoading = false }

        eventStore.refreshSourcesIfNecessary()
        eventStore.reset()
        rawMonthCache.removeAll()
        monthCacheOrder.removeAll()
        hasLoadedIncompleteReminders = false
        invalidateSearchIndex()

        await fetchAllDataInternal()
    }

    public func fetchAllData() async {
        guard isAuthorized else { return }
        isLoading = true
        defer { isLoading = false }
        await fetchAllDataInternal()
    }

    private func fetchAllDataInternal() async {
        refreshCalendarSources()
        let targetMonth = self.displayedMonth
        let monthKey = YearMonthKey(date: targetMonth)
        let gridDays = DateUtils.daysInMonthGrid(for: targetMonth)
        guard let firstDay = gridDays.first, let lastDay = gridDays.last else { return }

        let cal = DateUtils.calendar
        let rangeStart = cal.startOfDay(for: firstDay)
        let rangeEnd = DateUtils.endOfDay(for: lastDay)
        let queryStart = cal.startOfDay(for: DateUtils.addDays(-1, to: firstDay))
        let queryEnd = DateUtils.endOfDay(for: DateUtils.addDays(1, to: lastDay))

        let fetcher = StoreBackgroundFetcher(store: eventStore)
        let styles = calendarStyleCache
        let calendars = SendableCalendars(value: allCalendars)
        let reminderLists = SendableCalendars(value: allReminderLists)

        totalEventKitFetchCount += 1

        // 3 路全后台并发拉取（全量日历 + 全量清单），0ms 阻塞主线程
        async let eventsTask = fetcher.fetchEvents(start: rangeStart, end: rangeEnd, calendars: calendars, styles: styles)
        async let incompleteTask = fetcher.fetchIncompleteReminders(calendars: reminderLists, styles: styles)
        async let completedTask = fetcher.fetchCompletedReminders(start: queryStart, end: queryEnd, calendars: reminderLists, styles: styles)

        let (events, incomplete, completed) = await (eventsTask, incompleteTask, completedTask)

        self.rawIncompleteReminders = incomplete
        self.hasLoadedIncompleteReminders = true
        storeMonthCache(CachedMonthRawData(events: events, completedReminders: completed), for: monthKey)

        rebuildProjectedState()
        prefetchAdjacentMonths(around: targetMonth)
    }

    private func fetchMonthOnly(for targetMonth: Date) async {
        guard isAuthorized else { return }
        if !hasLoadedIncompleteReminders {
            await fetchAllData()
            return
        }

        let monthKey = YearMonthKey(date: targetMonth)
        guard !inFlightMonths.contains(monthKey) else { return }
        inFlightMonths.insert(monthKey)
        isLoading = true
        defer {
            inFlightMonths.remove(monthKey)
            isLoading = false
        }

        let data = await fetchSingleMonthRawData(for: targetMonth)
        storeMonthCache(data, for: monthKey)
        rebuildProjectedState()
        prefetchAdjacentMonths(around: targetMonth)
    }

    private func fetchSingleMonthRawData(for targetMonth: Date) async -> CachedMonthRawData {
        let gridDays = DateUtils.daysInMonthGrid(for: targetMonth)
        guard let firstDay = gridDays.first, let lastDay = gridDays.last else {
            return CachedMonthRawData(events: [], completedReminders: [])
        }
        let cal = DateUtils.calendar
        let rangeStart = cal.startOfDay(for: firstDay)
        let rangeEnd = DateUtils.endOfDay(for: lastDay)
        let queryStart = cal.startOfDay(for: DateUtils.addDays(-1, to: firstDay))
        let queryEnd = DateUtils.endOfDay(for: DateUtils.addDays(1, to: lastDay))

        let fetcher = StoreBackgroundFetcher(store: eventStore)
        let styles = calendarStyleCache
        let calendars = SendableCalendars(value: allCalendars)
        let reminderLists = SendableCalendars(value: allReminderLists)

        totalEventKitFetchCount += 1

        async let eventsTask = fetcher.fetchEvents(start: rangeStart, end: rangeEnd, calendars: calendars, styles: styles)
        async let completedTask = fetcher.fetchCompletedReminders(start: queryStart, end: queryEnd, calendars: reminderLists, styles: styles)

        let (events, completed) = await (eventsTask, completedTask)
        return CachedMonthRawData(events: events, completedReminders: completed)
    }

    /// 后台静默预取前后 2 个月入缓存，确保连续上下滚动无空白帧与 0-IPC 瞬切
    private func prefetchAdjacentMonths(around month: Date) {
        guard isAuthorized else { return }
        prefetchTask?.cancel()
        let candidates = [
            DateUtils.addMonths(1, to: month),
            DateUtils.addMonths(-1, to: month),
            DateUtils.addMonths(2, to: month),
            DateUtils.addMonths(-2, to: month),
        ]

        prefetchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard !Task.isCancelled, let self else { return }
            var fetchedAny = false
            for candidate in candidates {
                guard !Task.isCancelled else { return }
                let key = YearMonthKey(date: candidate)
                if self.rawMonthCache[key] == nil && !self.inFlightMonths.contains(key) {
                    self.inFlightMonths.insert(key)
                    let raw = await self.fetchSingleMonthRawData(for: candidate)
                    self.inFlightMonths.remove(key)
                    if !Task.isCancelled {
                        self.storeMonthCache(raw, for: key)
                        fetchedAny = true
                    }
                }
            }
            if fetchedAny && !Task.isCancelled {
                self.rebuildProjectedState()
            }
        }
    }

    private func storeMonthCache(_ data: CachedMonthRawData, for key: YearMonthKey) {
        rawMonthCache[key] = data
        touchMonthCacheKey(key)
        while monthCacheOrder.count > maxCachedMonths {
            let evicted = monthCacheOrder.removeFirst()
            rawMonthCache.removeValue(forKey: evicted)
        }
    }

    private func touchMonthCacheKey(_ key: YearMonthKey) {
        if let idx = monthCacheOrder.firstIndex(of: key) {
            monthCacheOrder.remove(at: idx)
        }
        monthCacheOrder.append(key)
    }

    // MARK: - 纯内存投影管道（0-IPC 派生多月连续网格、看板队列与单日日程）

    private func rebuildProjectedState() {
        let cal = DateUtils.calendar
        let targetMonth = self.displayedMonth
        let todayStart = cal.startOfDay(for: Date())
        let excluded = self.excludedCalendarIDs

        var monthItemsMap: [Date: [UnifiedItem]] = [:]
        var seenEventKeys = Set<String>()

        // 1. 投影所有已缓存月份的可见日历事件（去重跨月重复实例，保证跨月通栏连续无缝）
        for cached in rawMonthCache.values {
            for item in cached.events where !excluded.contains(item.listID) {
                let dedupeKey = item.eventIdentifier ?? item.id
                guard seenEventKeys.insert(dedupeKey).inserted else { continue }
                guard let start = item.startDate else { continue }
                let sDay = cal.startOfDay(for: start)
                var eDay = cal.startOfDay(for: item.endDate ?? start)
                if item.isAllDay && item.endDate == eDay && eDay > sDay {
                    eDay = cal.date(byAdding: .day, value: -1, to: eDay) ?? sDay
                }

                // 防止极端多年重复超长事件无限展开，单实例最多投影 90 天
                let maxEnd = cal.date(byAdding: .day, value: 90, to: sDay) ?? eDay
                let cappedEnd = min(eDay, maxEnd)
                var currDay = sDay
                while currDay <= cappedEnd {
                    monthItemsMap[currDay, default: []].append(item)
                    guard let nextDay = cal.date(byAdding: .day, value: 1, to: currDay) else { break }
                    currDay = nextDay
                }
            }
        }

        // 2. 投影全量可见未完成提醒 -> 多月网格 / 逾期 / 待办池 / 看板全量集合
        var overdue: [UnifiedItem] = []
        var undated: [UnifiedItem] = []
        var activeIncomplete: [UnifiedItem] = []
        activeIncomplete.reserveCapacity(rawIncompleteReminders.count)

        for item in rawIncompleteReminders where !item.isCompleted && !excluded.contains(item.listID) {
            activeIncomplete.append(item)
            if let due = item.startDate {
                let dueKey = cal.startOfDay(for: due)
                monthItemsMap[dueKey, default: []].append(item)
                if due < todayStart {
                    overdue.append(item)
                }
            } else {
                undated.append(item)
            }
        }

        // 3. 投影所有已缓存月份的可见已完成提醒（去重，同时服务单日折叠区与看板「已完成」列）
        var completedGrouped: [Date: [UnifiedItem]] = [:]
        var seenCompletedIDs = Set<String>()
        var recentCompleted: [UnifiedItem] = []
        for cached in rawMonthCache.values {
            for item in cached.completedReminders where !excluded.contains(item.listID) {
                guard seenCompletedIDs.insert(item.id).inserted else { continue }
                let refDate = item.startDate ?? Date()
                let dayKey = cal.startOfDay(for: refDate)
                completedGrouped[dayKey, default: []].append(item)
                recentCompleted.append(item)
            }
        }

        // 4. 排序每日事项、待办池、看板活跃队列与近期已完成
        for (day, list) in monthItemsMap {
            monthItemsMap[day] = sortAgendaItems(list)
        }

        let priorityThenTitleSort: (UnifiedItem, UnifiedItem) -> Bool = { a, b in
            if a.priority != b.priority {
                let p0 = a.priority == 0 ? 10 : a.priority
                let p1 = b.priority == 0 ? 10 : b.priority
                return p0 < p1
            }
            return a.title < b.title
        }

        undated.sort(by: priorityThenTitleSort)
        overdue.sort { a, b in
            if let d1 = a.startDate, let d2 = b.startDate, d1 != d2 { return d1 < d2 }
            return priorityThenTitleSort(a, b)
        }
        activeIncomplete.sort { a, b in
            switch (a.startDate, b.startDate) {
            case let (d1?, d2?):
                if d1 != d2 { return d1 < d2 }
                return priorityThenTitleSort(a, b)
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return priorityThenTitleSort(a, b)
            }
        }
        recentCompleted.sort { a, b in
            let d1 = a.startDate ?? .distantPast
            let d2 = b.startDate ?? .distantPast
            if d1 != d2 { return d1 > d2 }
            return a.title < b.title
        }
        if recentCompleted.count > 60 {
            recentCompleted.removeSubrange(60...)
        }

        // 5. 清空按周缓存并递增版本号（只重算当前可见 7~8 周），同时兼容更新单月快照
        let snapshot = MonthGridSnapshot.build(for: targetMonth, monthItemsByDate: monthItemsMap)
        self.weekSnapshotCache.removeAll(keepingCapacity: true)

        self.overdueItems = overdue
        self.backlogItems = undated
        self.allActiveIncompleteReminders = activeIncomplete
        self.recentCompletedReminders = recentCompleted
        self.monthItemsByDate = monthItemsMap
        self.completedItemsByDate = completedGrouped
        self.monthGridSnapshot = snapshot
        self.weekDataRevision &+= 1
        rebuildBacklogGroups()
        self.agendaItems = self.items(for: self.selectedDate)
        self.updateConflicts(for: self.selectedDate)
    }

    /// O(B) Dictionary 分组构建待办池清单列表（取代 BacklogView 每帧 O(L×B) 嵌套过滤）
    private func rebuildBacklogGroups() {
        guard !backlogItems.isEmpty else {
            self.backlogGroups = []
            return
        }

        let byListID = Dictionary(grouping: backlogItems, by: \.listID)
        var groups: [BacklogListGroup] = []
        var handledIDs = Set<String>()

        for list in allReminderLists where !excludedCalendarIDs.contains(list.calendarIdentifier) {
            let id = list.calendarIdentifier
            handledIDs.insert(id)
            guard let listItems = byListID[id], !listItems.isEmpty else { continue }
            let color = calendarStyleCache[id]?.color ?? Color(cgColor: list.cgColor)
            groups.append(BacklogListGroup(
                id: id,
                title: list.title,
                color: color,
                items: listItems
            ))
        }

        var orphanItems: [UnifiedItem] = []
        for (listID, items) in byListID where !handledIDs.contains(listID) {
            orphanItems.append(contentsOf: items)
        }
        if !orphanItems.isEmpty {
            groups.append(BacklogListGroup(
                id: "other",
                title: "其他待办",
                color: .secondary,
                items: orphanItems
            ))
        }

        self.backlogGroups = groups
    }

    public func updateConflicts(for day: Date) {
        let dayItems = self.items(for: day)
        let timedEvents = dayItems.filter { $0.type == .event && !$0.isAllDay && $0.startDate != nil && $0.endDate != nil }
        var newConflicts: [String: String] = [:]
        if timedEvents.count > 1 {
            for i in 0..<timedEvents.count {
                let e1 = timedEvents[i]
                guard let s1 = e1.startDate, let end1 = e1.endDate, s1 < end1 else { continue }
                for j in (i + 1)..<timedEvents.count {
                    let e2 = timedEvents[j]
                    guard let s2 = e2.startDate, let end2 = e2.endDate, s2 < end2 else { continue }
                    if s1 < end2 && end1 > s2 {
                        if newConflicts[e1.id] == nil {
                            newConflicts[e1.id] = "与「\(e2.title)」时间重叠"
                        }
                        if newConflicts[e2.id] == nil {
                            newConflicts[e2.id] = "与「\(e1.title)」时间重叠"
                        }
                    }
                }
            }
        }
        self.conflictingEventIDs = newConflicts
    }

    // MARK: - 查询辅助

    public func items(for day: Date) -> [UnifiedItem] {
        let dayKey = DateUtils.startOfDay(for: day)
        if let mItems = monthItemsByDate[dayKey] {
            return mItems.filter { !$0.isCompleted }
        }
        return []
    }

    public func completedItems(for day: Date) -> [UnifiedItem] {
        let dayKey = DateUtils.startOfDay(for: day)
        var list = completedItemsByDate[dayKey] ?? []
        if let mList = monthItemsByDate[dayKey] {
            for item in mList where item.isCompleted {
                if !list.contains(where: { $0.id == item.id }) {
                    list.append(item)
                }
            }
        }
        return list
    }

    public func monthItems(for day: Date) -> [UnifiedItem] {
        let dayKey = DateUtils.startOfDay(for: day)
        return monthItemsByDate[dayKey] ?? []
    }

    private func resolveEKReminder(id: String) -> EKReminder? {
        eventStore.calendarItem(withIdentifier: id) as? EKReminder
    }

    private func resolveEKEvent(item: UnifiedItem) -> EKEvent? {
        if let eventID = item.eventIdentifier, let ev = eventStore.event(withIdentifier: eventID) {
            return ev
        }
        return eventStore.calendarItem(withIdentifier: item.id) as? EKEvent
    }

    // MARK: - 全局全量穿透搜索（常驻 UTF-8 扁平索引：打开预热 1 次，后续每次击键 0-IPC）

    private func invalidateSearchIndex() {
        isSearchIndexDirty = true
        searchIndexBuildTask?.cancel()
        searchIndexBuildTask = nil
    }

    /// 打开全局搜索框时后台静默预热语料索引（复用内存未完成提醒，减少 1 次 IPC）
    public func prewarmGlobalSearchIndex() async {
        guard isAuthorized else { return }
        _ = await ensureGlobalSearchIndex()
    }

    private func ensureGlobalSearchIndex() async -> GlobalSearchIndex {
        if let index = cachedSearchIndex, !isSearchIndexDirty {
            return index
        }
        if let existingTask = searchIndexBuildTask {
            return await existingTask.value
        }

        let fetcher = StoreBackgroundFetcher(store: eventStore)
        let styles = calendarStyleCache
        let cal = DateUtils.calendar
        let oneYearAgo = cal.date(byAdding: .year, value: -1, to: Date()) ?? Date()
        let twoYearsLater = cal.date(byAdding: .year, value: 2, to: Date()) ?? Date()
        let sendableCals = SendableCalendars(value: allCalendars)
        let sendableLists = SendableCalendars(value: allReminderLists)
        let cachedIncomplete: [UnifiedItem]? = hasLoadedIncompleteReminders ? rawIncompleteReminders : nil

        totalSearchCorpusFetchCount += 1

        let task = Task<GlobalSearchIndex, Never> {
            async let incompleteTask: [UnifiedItem] = cachedIncomplete != nil
                ? cachedIncomplete!
                : await fetcher.fetchIncompleteReminders(calendars: sendableLists, styles: styles)
            async let completedTask = fetcher.fetchCompletedReminders(start: oneYearAgo, end: Date(), calendars: sendableLists, styles: styles)
            async let eventsTask = fetcher.fetchEvents(start: oneYearAgo, end: twoYearsLater, calendars: sendableCals, styles: styles)

            let (incomplete, completed, events) = await (incompleteTask, completedTask, eventsTask)
            return await Task.detached(priority: .userInitiated) {
                var corpus: [UnifiedItem] = []
                corpus.reserveCapacity(incomplete.count + completed.count + events.count)
                corpus.append(contentsOf: incomplete)
                corpus.append(contentsOf: completed)
                corpus.append(contentsOf: events)
                return GlobalSearchIndex(items: corpus)
            }.value
        }

        searchIndexBuildTask = task
        let index = await task.value
        if !Task.isCancelled {
            cachedSearchIndex = index
            isSearchIndexDirty = false
        }
        searchIndexBuildTask = nil
        return index
    }

    public func performGlobalSearch(query: String) async -> [UnifiedItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isAuthorized else { return [] }

        if trimmed.isEmpty {
            var baseList = agendaItems + backlogItems + overdueItems
            var seen = Set<String>()
            baseList = baseList.filter { seen.insert($0.id).inserted }
            return baseList
        }

        let index = await ensureGlobalSearchIndex()
        let targetCalendars = activeCalendars.isEmpty ? allCalendars : activeCalendars
        let targetReminderLists = activeReminderLists.isEmpty ? allReminderLists : activeReminderLists
        var allowedIDs = Set<String>(minimumCapacity: targetCalendars.count + targetReminderLists.count)
        for c in targetCalendars { allowedIDs.insert(c.calendarIdentifier) }
        for l in targetReminderLists { allowedIDs.insert(l.calendarIdentifier) }

        return index.search(query: trimmed, allowedListIDs: allowedIDs)
    }

    private func sortAgendaItems(_ items: [UnifiedItem]) -> [UnifiedItem] {
        items.sorted { item1, item2 in
            if item1.isAllDay != item2.isAllDay {
                return item1.isAllDay && !item2.isAllDay
            }
            if let d1 = item1.startDate, let d2 = item2.startDate {
                if d1 != d2 { return d1 < d2 }
            }
            let p1 = item1.priority == 0 ? 10 : item1.priority
            let p2 = item2.priority == 0 ? 10 : item2.priority
            if p1 != p2 {
                return p1 < p2
            }
            return item1.title < item2.title
        }
    }

    // MARK: - 快捷操作与修改（0ms 乐观快照更新 + 屏蔽自写 StoreChanged）

    private func suppressSelfTriggeredReload() {
        // shortcut: 500ms 窗口内忽略自写触发的 EKEventStoreChanged，若多端同时写入 iCloud 将在下次操作或手动刷新对齐
        selfWriteSuppressUntil = ContinuousClock.now + .milliseconds(500)
        invalidateSearchIndex()
    }

    public func moveReminder(byID itemID: String, toCalendarID targetCalendarID: String) {
        guard let targetCalendar = allReminderLists.first(where: { $0.calendarIdentifier == targetCalendarID }),
              let reminder = resolveEKReminder(id: itemID) else {
            return
        }
        reminder.calendar = targetCalendar

        let style = calendarStyleCache[targetCalendarID] ?? CalendarStyle.from(cgColor: targetCalendar.cgColor)
        for i in 0..<rawIncompleteReminders.count where rawIncompleteReminders[i].id == itemID {
            rawIncompleteReminders[i].listID = targetCalendarID
            rawIncompleteReminders[i].listName = targetCalendar.title
            rawIncompleteReminders[i].listColor = style.color
            rawIncompleteReminders[i].isLightColor = style.isLight
        }
        rebuildProjectedState()

        suppressSelfTriggeredReload()
        Task { [weak self] in
            guard let self else { return }
            do {
                try self.eventStore.save(reminder, commit: true)
            } catch {
                print("Failed to move reminder to calendar")
                self.scheduleDebouncedReload()
            }
        }
    }

    public func setReminderCompletion(byID id: String, completed: Bool) {
        guard let item = findItem(byID: id), item.type == .reminder else { return }
        if item.isCompleted != completed {
            toggleReminderCompletion(item)
        }
    }

    /// 看板拖拽辅助：将任意待办（含已完成项）恢复为未完成并原子排期或退回待办池（单次 EventKit 提交）
    public func moveReminderOnBoard(byID id: String, toDueDate targetDate: Date?) {
        guard let item = findItem(byID: id), item.type == .reminder else { return }
        guard let reminder = resolveEKReminder(id: id) else { return }

        let cal = DateUtils.calendar
        reminder.isCompleted = false
        reminder.completionDate = nil

        let newDate: Date?
        let isAllDay: Bool
        if let targetDate {
            let targetDay = cal.startOfDay(for: targetDate)
            var components = cal.dateComponents([.year, .month, .day], from: targetDay)
            if let oldComponents = reminder.dueDateComponents, let hour = oldComponents.hour, let min = oldComponents.minute {
                components.hour = hour
                components.minute = min
            }
            components.calendar = cal
            components.timeZone = cal.timeZone
            reminder.dueDateComponents = components
            newDate = components.date ?? targetDay
            isAllDay = components.hour == nil
        } else {
            reminder.dueDateComponents = nil
            newDate = nil
            isAllDay = true
        }

        // 0ms 乐观更新内存快照
        for (k, var cached) in rawMonthCache {
            cached.completedReminders.removeAll(where: { $0.id == id })
            rawMonthCache[k] = cached
        }
        var updated = item
        updated.isCompleted = false
        updated.startDate = newDate
        updated.isAllDay = isAllDay

        if let idx = rawIncompleteReminders.firstIndex(where: { $0.id == id }) {
            rawIncompleteReminders[idx] = updated
        } else {
            rawIncompleteReminders.insert(updated, at: 0)
        }
        rebuildProjectedState()

        suppressSelfTriggeredReload()
        Task { [weak self] in
            guard let self else { return }
            do {
                try self.eventStore.save(reminder, commit: true)
            } catch {
                print("Failed to move reminder on board")
                self.scheduleDebouncedReload()
            }
        }
    }

    public func toggleReminderCompletion(_ item: UnifiedItem) {
        guard let reminder = resolveEKReminder(id: item.id) else { return }
        let newStatus = !reminder.isCompleted
        let completionDate = newStatus ? Date() : nil
        reminder.isCompleted = newStatus
        reminder.completionDate = completionDate

        // 0ms 同步更新全量原始快照并重建投影
        if newStatus {
            rawIncompleteReminders.removeAll(where: { $0.id == item.id })
            var completedItem = item
            completedItem.isCompleted = true
            let cDate = completionDate ?? item.startDate ?? Date()
            completedItem.startDate = cDate
            let key = YearMonthKey(date: cDate)
            if var cached = rawMonthCache[key] {
                if !cached.completedReminders.contains(where: { $0.id == item.id }) {
                    cached.completedReminders.insert(completedItem, at: 0)
                    rawMonthCache[key] = cached
                }
            }
        } else {
            var restored = item
            restored.isCompleted = false
            for (k, var cached) in rawMonthCache {
                cached.completedReminders.removeAll(where: { $0.id == item.id })
                rawMonthCache[k] = cached
            }
            if !rawIncompleteReminders.contains(where: { $0.id == item.id }) {
                rawIncompleteReminders.append(restored)
            }
        }
        rebuildProjectedState()

        let shouldReloadNextOccurrence = newStatus && (item.isRecurring || reminder.hasRecurrenceRules)
        suppressSelfTriggeredReload()
        Task { [weak self] in
            guard let self else { return }
            do {
                try self.eventStore.save(reminder, commit: true)
                if shouldReloadNextOccurrence {
                    // 重复提醒完成后系统会异步生成下一次实例，稍后拉取以立即展示下一期
                    self.scheduleDebouncedReload()
                }
            } catch {
                print("Failed to save reminder completion")
                self.scheduleDebouncedReload()
            }
        }
    }

    public func findItem(byID id: String) -> UnifiedItem? {
        if let item = rawIncompleteReminders.first(where: { $0.id == id }) { return item }
        if let item = agendaItems.first(where: { $0.id == id }) { return item }
        for cached in rawMonthCache.values {
            if let item = cached.events.first(where: { $0.id == id }) { return item }
            if let item = cached.completedReminders.first(where: { $0.id == id }) { return item }
        }
        for dayItems in monthItemsByDate.values {
            if let item = dayItems.first(where: { $0.id == id }) { return item }
        }
        if let reminder = resolveEKReminder(id: id) {
            return StoreBackgroundFetcher.convertReminder(reminder, calendar: DateUtils.calendar, styles: calendarStyleCache)
        }
        if let event = eventStore.calendarItem(withIdentifier: id) as? EKEvent {
            return StoreBackgroundFetcher.convertEvent(event, styles: calendarStyleCache)
        }
        return nil
    }

    public func scheduleItem(byID id: String, to date: Date) {
        guard let item = findItem(byID: id) else { return }
        schedule(item: item, to: date)
    }

    public func unscheduleToBacklog(byID id: String, toCalendarID: String? = nil) {
        guard let item = findItem(byID: id) else { return }
        let targetCalendar = toCalendarID.flatMap { calID in allReminderLists.first(where: { $0.calendarIdentifier == calID }) }

        if item.type == .reminder, let reminder = resolveEKReminder(id: item.id) {
            reminder.dueDateComponents = nil
            reminder.recurrenceRules = nil
            if let targetCalendar = targetCalendar {
                reminder.calendar = targetCalendar
            }

            var updated = item
            updated.startDate = nil
            updated.isAllDay = true
            updated.isRecurring = false
            updated.recurrence = nil
            if let targetCalendar = targetCalendar {
                let style = calendarStyleCache[targetCalendar.calendarIdentifier] ?? CalendarStyle.from(cgColor: targetCalendar.cgColor)
                updated.listID = targetCalendar.calendarIdentifier
                updated.listName = targetCalendar.title
                updated.listColor = style.color
                updated.isLightColor = style.isLight
            }

            if let idx = rawIncompleteReminders.firstIndex(where: { $0.id == item.id }) {
                rawIncompleteReminders[idx] = updated
            } else {
                rawIncompleteReminders.insert(updated, at: 0)
            }
            rebuildProjectedState()

            suppressSelfTriggeredReload()
            Task { [weak self] in
                guard let self else { return }
                do {
                    try self.eventStore.save(reminder, commit: true)
                } catch {
                    print("Failed to unschedule reminder")
                    self.scheduleDebouncedReload()
                }
            }
        } else if item.type == .event, let event = resolveEKEvent(item: item) {
            let reminder = EKReminder(eventStore: eventStore)
            reminder.title = event.title
            reminder.notes = event.notes
            reminder.priority = 0
            if let loc = ItemLocation.from(event: event) {
                ItemLocation.apply(loc, to: reminder)
            }
            let targetList = targetCalendar ?? activeReminderLists.first ?? eventStore.defaultCalendarForNewReminders() ?? allReminderLists.first
            reminder.calendar = targetList

            suppressSelfTriggeredReload()
            do {
                try eventStore.remove(event, span: .thisEvent, commit: false)
                try eventStore.save(reminder, commit: false)
                try eventStore.commit()

                for (k, var cached) in rawMonthCache {
                    cached.events.removeAll(where: { $0.id == item.id })
                    rawMonthCache[k] = cached
                }
                let newItem = StoreBackgroundFetcher.convertReminder(reminder, calendar: DateUtils.calendar, styles: calendarStyleCache)
                rawIncompleteReminders.insert(newItem, at: 0)
                rebuildProjectedState()
            } catch {
                print("Failed to convert event to backlog reminder")
                scheduleDebouncedReload()
            }
        }
    }

    public func scheduleToToday(_ item: UnifiedItem) {
        schedule(item: item, to: DateUtils.startOfDay(for: Date()))
    }

    public func scheduleToTomorrow(_ item: UnifiedItem) {
        schedule(item: item, to: DateUtils.startOfDay(for: DateUtils.addDays(1, to: Date())))
    }

    public func rescheduleAllOverdueToToday() {
        let items = overdueItems
        guard !items.isEmpty else { return }

        let cal = DateUtils.calendar
        let targetDay = cal.startOfDay(for: Date())
        let baseComps = cal.dateComponents([.year, .month, .day], from: targetDay)
        var remindersToSave: [EKReminder] = []
        var updatedDates: [String: (Date, Bool)] = [:]

        for item in items {
            guard let reminder = resolveEKReminder(id: item.id) else { continue }
            var comps = baseComps
            if let old = reminder.dueDateComponents, let hour = old.hour, let min = old.minute {
                comps.hour = hour
                comps.minute = min
            }
            comps.calendar = cal
            comps.timeZone = cal.timeZone
            reminder.dueDateComponents = comps
            remindersToSave.append(reminder)
            updatedDates[item.id] = (comps.date ?? targetDay, comps.hour == nil)
        }

        for i in 0..<rawIncompleteReminders.count {
            if let (newDate, isAllDay) = updatedDates[rawIncompleteReminders[i].id] {
                rawIncompleteReminders[i].startDate = newDate
                rawIncompleteReminders[i].isAllDay = isAllDay
            }
        }
        rebuildProjectedState()

        suppressSelfTriggeredReload()
        Task { [weak self] in
            guard let self else { return }
            do {
                for reminder in remindersToSave {
                    try self.eventStore.save(reminder, commit: false)
                }
                try self.eventStore.commit()
            } catch {
                print("Failed to batch reschedule overdue reminders")
                self.scheduleDebouncedReload()
            }
        }
    }

    public func schedule(item: UnifiedItem, to date: Date) {
        let cal = DateUtils.calendar
        let targetDay = cal.startOfDay(for: date)

        if item.type == .reminder, let reminder = resolveEKReminder(id: item.id) {
            var components = cal.dateComponents([.year, .month, .day], from: targetDay)
            if let oldComponents = reminder.dueDateComponents, let hour = oldComponents.hour, let min = oldComponents.minute {
                components.hour = hour
                components.minute = min
            }
            components.calendar = cal
            components.timeZone = cal.timeZone
            reminder.dueDateComponents = components

            let newDate = components.date ?? targetDay
            let isAllDay = components.hour == nil
            if let idx = rawIncompleteReminders.firstIndex(where: { $0.id == item.id }) {
                rawIncompleteReminders[idx].startDate = newDate
                rawIncompleteReminders[idx].isAllDay = isAllDay
            } else {
                var updated = item
                updated.startDate = newDate
                updated.isAllDay = isAllDay
                rawIncompleteReminders.append(updated)
            }
            rebuildProjectedState()

            suppressSelfTriggeredReload()
            Task { [weak self] in
                guard let self else { return }
                do {
                    try self.eventStore.save(reminder, commit: true)
                } catch {
                    print("Failed to reschedule reminder")
                    self.scheduleDebouncedReload()
                }
            }
        } else if item.type == .event, let event = resolveEKEvent(item: item) {
            let duration = event.endDate.timeIntervalSince(event.startDate)
            let originalComponents = cal.dateComponents([.hour, .minute, .second], from: event.startDate)
            var newStartComponents = cal.dateComponents([.year, .month, .day], from: targetDay)
            newStartComponents.hour = originalComponents.hour ?? 9
            newStartComponents.minute = originalComponents.minute ?? 0
            newStartComponents.calendar = cal
            newStartComponents.timeZone = cal.timeZone

            if let newStart = cal.date(from: newStartComponents) {
                let newEnd = newStart.addingTimeInterval(duration)
                event.startDate = newStart
                event.endDate = newEnd

                var updated = item
                updated.startDate = newStart
                updated.endDate = newEnd

                // 更新已缓存的月份数据
                for (k, var cached) in rawMonthCache {
                    cached.events.removeAll(where: { $0.id == item.id })
                    rawMonthCache[k] = cached
                }
                let targetKey = YearMonthKey(date: newStart)
                if var targetCached = rawMonthCache[targetKey] {
                    targetCached.events.append(updated)
                    rawMonthCache[targetKey] = targetCached
                }
                rebuildProjectedState()

                suppressSelfTriggeredReload()
                Task { [weak self] in
                    guard let self else { return }
                    do {
                        try self.eventStore.save(event, span: .thisEvent, commit: true)
                    } catch {
                        print("Failed to reschedule event")
                        self.scheduleDebouncedReload()
                    }
                }
            }
        }
    }

    public func cyclePriority(_ item: UnifiedItem) {
        guard let reminder = resolveEKReminder(id: item.id) else { return }
        let nextPriority: Int
        switch reminder.priority {
        case 0: nextPriority = 1
        case 1...4: nextPriority = 5
        case 5...8: nextPriority = 9
        default: nextPriority = 0
        }
        setReminderPriority(item, priority: nextPriority)
    }

    public func setReminderPriority(_ item: UnifiedItem, priority: Int) {
        guard let reminder = resolveEKReminder(id: item.id) else { return }
        reminder.priority = priority
        for i in 0..<rawIncompleteReminders.count where rawIncompleteReminders[i].id == item.id {
            rawIncompleteReminders[i].priority = priority
        }
        rebuildProjectedState()

        suppressSelfTriggeredReload()
        do {
            try eventStore.save(reminder, commit: true)
        } catch {
            print("Failed to set reminder priority")
            scheduleDebouncedReload()
        }
    }

    public func updateReminder(
        id: String,
        title: String,
        notes: String?,
        priority: Int,
        dueDate: Date?,
        isAllDay: Bool,
        calendarID: String,
        recurrence: RecurrenceConfig? = nil,
        location: ItemLocation? = nil
    ) {
        guard let reminder = resolveEKReminder(id: id) else { return }
        let cal = DateUtils.calendar
        reminder.title = title
        reminder.notes = notes
        reminder.priority = priority

        if let dueDate = dueDate {
            var comps: DateComponents
            if isAllDay {
                comps = cal.dateComponents([.year, .month, .day], from: dueDate)
            } else {
                comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: dueDate)
            }
            comps.calendar = cal
            comps.timeZone = cal.timeZone
            reminder.dueDateComponents = comps
        } else {
            reminder.dueDateComponents = nil
        }

        // 无截止日期的提醒事项不支持重复，避免系统拒绝保存
        RecurrenceConfig.apply(dueDate == nil ? nil : recurrence, to: reminder)
        ItemLocation.apply(location, to: reminder)

        if let targetCal = allReminderLists.first(where: { $0.calendarIdentifier == calendarID }) {
            reminder.calendar = targetCal
        }

        suppressSelfTriggeredReload()
        do {
            try eventStore.save(reminder, commit: true)
            let updated = StoreBackgroundFetcher.convertReminder(reminder, calendar: cal, styles: calendarStyleCache)
            if let idx = rawIncompleteReminders.firstIndex(where: { $0.id == id }) {
                rawIncompleteReminders[idx] = updated
            } else if !reminder.isCompleted {
                rawIncompleteReminders.append(updated)
            }
            rebuildProjectedState()
        } catch {
            print("Error saving reminder")
            scheduleDebouncedReload()
        }
    }

    public func updateEvent(
        item: UnifiedItem,
        title: String,
        notes: String?,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool,
        calendarID: String,
        recurrence: RecurrenceConfig? = nil,
        location: ItemLocation? = nil,
        span: EventSaveSpan = .thisEvent
    ) {
        guard let event = resolveEKEvent(item: item) else { return }
        let recurrenceChanged = (item.recurrence != recurrence)
        event.title = title
        event.notes = notes
        event.isAllDay = isAllDay
        event.startDate = startDate
        event.endDate = MonthDaySelection.eventKitEnd(start: startDate, end: endDate, isAllDay: isAllDay)
        RecurrenceConfig.apply(recurrence, to: event)
        ItemLocation.apply(location, to: event)

        if let targetCal = allCalendars.first(where: { $0.calendarIdentifier == calendarID }) {
            event.calendar = targetCal
        }

        let effectiveSpan: EventSaveSpan = recurrenceChanged ? .futureEvents : span
        let needsSeriesReload = (effectiveSpan == .futureEvents) || recurrenceChanged || (recurrence != nil)
        _ = saveEventChange(event, replacing: item, span: effectiveSpan, refreshAllMonths: needsSeriesReload)
    }

    func resizeEvent(_ item: UnifiedItem, interval: DateInterval) -> Bool {
        // 避免覆盖拖动期间已同步的日期变动或误改重复日程的其他实例。
        guard let event = resolveEKEvent(item: item), event.calendar.allowsContentModifications,
              event.startDate == item.startDate, event.endDate == item.endDate,
              event.isAllDay == item.isAllDay else {
            scheduleDebouncedReload()
            return false
        }
        let end = MonthDaySelection.eventKitEnd(start: interval.start, end: interval.end, isAllDay: item.isAllDay)
        guard interval.start != event.startDate || end != event.endDate else { return true }
        if interval.start != event.startDate { event.startDate = interval.start }
        if end != event.endDate { event.endDate = end }
        return saveEventChange(event, replacing: item, span: .thisEvent, refreshAllMonths: false)
    }

    private func saveEventChange(
        _ event: EKEvent,
        replacing item: UnifiedItem,
        span: EventSaveSpan = .thisEvent,
        refreshAllMonths: Bool = false
    ) -> Bool {
        suppressSelfTriggeredReload()
        do {
            try eventStore.save(event, span: span.ekSpan, commit: true)
            if refreshAllMonths {
                rawMonthCache.removeAll()
                monthCacheOrder.removeAll()
                Task { [weak self] in
                    await self?.fetchAllData()
                }
                return true
            }
            let updated = StoreBackgroundFetcher.convertEvent(event, styles: calendarStyleCache)
            // 跨月日程可能只缓存了结束月，更新所有与新时段相交的月份。
            let cal = DateUtils.calendar
            for (key, var cached) in rawMonthCache {
                cached.events.removeAll(where: { $0.id == item.id })
                if let first = cal.date(from: DateComponents(year: key.year, month: key.month, day: 1)),
                   let next = cal.date(byAdding: .month, value: 1, to: first),
                   event.startDate < next && event.endDate > first {
                    cached.events.append(updated)
                }
                rawMonthCache[key] = cached
            }
            rebuildProjectedState()
            return true
        } catch {
            print("Error saving event")
            event.rollback()
            scheduleDebouncedReload()
            return false
        }
    }

    public func createReminder(
        title: String,
        dueDate: Date? = nil,
        isAllDay: Bool = true,
        priority: Int = 0,
        calendarID: String? = nil,
        notes: String? = nil,
        recurrence: RecurrenceConfig? = nil,
        location: ItemLocation? = nil
    ) {
        let cal = DateUtils.calendar
        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = title
        reminder.notes = notes
        reminder.priority = priority

        if let dueDate = dueDate {
            var comp: DateComponents
            if isAllDay {
                comp = cal.dateComponents([.year, .month, .day], from: dueDate)
            } else {
                comp = cal.dateComponents([.year, .month, .day, .hour, .minute], from: dueDate)
            }
            comp.calendar = cal
            comp.timeZone = cal.timeZone
            reminder.dueDateComponents = comp
        }

        RecurrenceConfig.apply(dueDate == nil ? nil : recurrence, to: reminder)
        ItemLocation.apply(location, to: reminder)

        if let calID = calendarID, let calendar = allReminderLists.first(where: { $0.calendarIdentifier == calID }) {
            reminder.calendar = calendar
        } else {
            let defaultList = eventStore.defaultCalendarForNewReminders()
            if let defaultList = defaultList, !excludedCalendarIDs.contains(defaultList.calendarIdentifier) {
                reminder.calendar = defaultList
            } else {
                reminder.calendar = activeReminderLists.first ?? defaultList ?? allReminderLists.first
            }
        }

        suppressSelfTriggeredReload()
        do {
            try eventStore.save(reminder, commit: true)
            let created = StoreBackgroundFetcher.convertReminder(reminder, calendar: cal, styles: calendarStyleCache)
            rawIncompleteReminders.insert(created, at: 0)
            rebuildProjectedState()
        } catch {
            print("Failed to create reminder")
            scheduleDebouncedReload()
        }
    }

    public func createEvent(
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool = false,
        calendarID: String? = nil,
        notes: String? = nil,
        recurrence: RecurrenceConfig? = nil,
        location: ItemLocation? = nil
    ) {
        let event = EKEvent(eventStore: eventStore)
        event.title = title
        event.startDate = startDate
        event.isAllDay = isAllDay
        event.endDate = MonthDaySelection.eventKitEnd(start: startDate, end: endDate, isAllDay: isAllDay)
        event.notes = notes
        RecurrenceConfig.apply(recurrence, to: event)
        ItemLocation.apply(location, to: event)

        if let calID = calendarID, let calendar = allCalendars.first(where: { $0.calendarIdentifier == calID }) {
            event.calendar = calendar
        } else {
            let defaultCal = eventStore.defaultCalendarForNewEvents
            if let defaultCal = defaultCal, !excludedCalendarIDs.contains(defaultCal.calendarIdentifier) {
                event.calendar = defaultCal
            } else {
                event.calendar = activeCalendars.first ?? defaultCal ?? allCalendars.first
            }
        }

        suppressSelfTriggeredReload()
        do {
            try eventStore.save(event, span: .thisEvent, commit: true)
            if recurrence != nil {
                rawMonthCache.removeAll()
                monthCacheOrder.removeAll()
                Task { [weak self] in
                    await self?.fetchAllData()
                }
                return
            }
            let created = StoreBackgroundFetcher.convertEvent(event, styles: calendarStyleCache)
            let key = YearMonthKey(date: startDate)
            if var cached = rawMonthCache[key] {
                cached.events.append(created)
                rawMonthCache[key] = cached
            }
            rebuildProjectedState()
        } catch {
            print("Failed to create event")
            scheduleDebouncedReload()
        }
    }

    public func deleteItem(_ item: UnifiedItem, span: EventSaveSpan = .thisEvent) {
        suppressSelfTriggeredReload()
        do {
            if item.type == .reminder, let reminder = resolveEKReminder(id: item.id) {
                try eventStore.remove(reminder, commit: true)
                rawIncompleteReminders.removeAll(where: { $0.id == item.id })
                for (k, var cached) in rawMonthCache {
                    cached.completedReminders.removeAll(where: { $0.id == item.id })
                    rawMonthCache[k] = cached
                }
            } else if item.type == .event, let event = resolveEKEvent(item: item) {
                try eventStore.remove(event, span: span.ekSpan, commit: true)
                if span == .futureEvents {
                    rawMonthCache.removeAll()
                    monthCacheOrder.removeAll()
                    Task { [weak self] in
                        await self?.fetchAllData()
                    }
                    return
                }
                for (k, var cached) in rawMonthCache {
                    cached.events.removeAll(where: { $0.id == item.id })
                    rawMonthCache[k] = cached
                }
            }
            rebuildProjectedState()
        } catch {
            print("Failed to delete item")
            scheduleDebouncedReload()
        }
    }

    // MARK: - 系统变更监听与防抖

    private func setupNotificationObserver() {
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if let until = self.selfWriteSuppressUntil, ContinuousClock.now < until {
                    return
                }
                self.scheduleDebouncedReload()
            }
        }
    }

    public func scheduleDebouncedReload() {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 200_000_000) // 200ms 防抖合并外部变更
            guard !Task.isCancelled, let self else { return }
            self.rawMonthCache.removeAll()
            self.monthCacheOrder.removeAll()
            self.hasLoadedIncompleteReminders = false
            self.invalidateSearchIndex()
            await self.fetchAllData()
        }
    }
}
