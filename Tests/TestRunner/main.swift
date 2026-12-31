import EventKit
import Foundation
import SwiftUI
import DuoLifeCore

print("==> Running DuoLife unit verification tests...")

// Test 1: DateUtils same day
let now = Date()
assert(DateUtils.isSameDay(now, now), "Test 1 Failed: Same day should match")
let tomorrow = DateUtils.addDays(1, to: now)
assert(!DateUtils.isSameDay(now, tomorrow), "Test 1 Failed: Tomorrow is not same day")
print("✅ Test 1 Passed: DateUtils.isSameDay")

// Test 2: Month grid calculations
let grid = DateUtils.daysInMonthGrid(for: now)
assert(grid.count % 7 == 0, "Test 2 Failed: Grid count must be multiple of 7")
assert(grid.count >= 28 && grid.count <= 42, "Test 2 Failed: Grid count out of range")
print("✅ Test 2 Passed: DateUtils.daysInMonthGrid (grid count = \(grid.count))")

// Test 3: Header formatting
let monthHeader = DateUtils.formatMonthHeader(now)
assert(!monthHeader.isEmpty, "Test 3 Failed: Month header empty")
let dayHeader = DateUtils.formatDayHeader(now)
assert(dayHeader.contains("今天"), "Test 3 Failed: Day header should indicate today")
print("✅ Test 3 Passed: DateUtils headers ('\(monthHeader)', '\(dayHeader)')")

// Test 4: UnifiedItem undated logic
let undatedReminder = UnifiedItem(
    id: "test-1",
    title: "买静音鼠标",
    type: .reminder,
    startDate: nil,
    endDate: nil
)
assert(undatedReminder.isUndated, "Test 4 Failed: Undated reminder should be isUndated")

let datedReminder = UnifiedItem(
    id: "test-2",
    title: "交电费",
    type: .reminder,
    startDate: now,
    endDate: nil
)
assert(!datedReminder.isUndated, "Test 4 Failed: Dated reminder is not undated")

let event = UnifiedItem(
    id: "test-3",
    title: "团队例会",
    type: .event,
    startDate: now,
    endDate: now.addingTimeInterval(3600)
)
assert(!event.isUndated, "Test 4 Failed: Event is not undated")
print("✅ Test 4 Passed: UnifiedItem.isUndated logic")

// Test 5: FilterPreferences
let testExcluded: Set<String> = ["packing-list-id", "clean-routine-id"]
FilterPreferences.saveExcludedIDs(testExcluded)
let loaded = FilterPreferences.loadExcludedIDs()
assert(loaded == testExcluded, "Test 5 Failed: FilterPreferences mismatch")
FilterPreferences.saveExcludedIDs([])
print("✅ Test 5 Passed: FilterPreferences save and load")

// Test 6: AppMode & Dual Mode Presets
assert(AppMode.allCases.count == 2, "Test 6 Failed: AppMode must have 2 cases")
assert(AppMode.work.title == "工作模式", "Test 6 Failed: Work mode title")
assert(AppMode.life.title == "生活模式", "Test 6 Failed: Life mode title")

// 保存工作模式预设
let workExclusions: Set<String> = ["personal-reminders", "family-calendar"]
FilterPreferences.saveExcludedIDs(workExclusions, for: .work)

// 保存生活模式预设
let lifeExclusions: Set<String> = ["work-meetings", "sprint-backlog"]
FilterPreferences.saveExcludedIDs(lifeExclusions, for: .life)

// 验证两套模式预设互不干扰
let loadedWork = FilterPreferences.loadExcludedIDs(for: .work)
let loadedLife = FilterPreferences.loadExcludedIDs(for: .life)
assert(loadedWork == workExclusions, "Test 6 Failed: Work exclusions mismatch")
assert(loadedLife == lifeExclusions, "Test 6 Failed: Life exclusions mismatch")
assert(loadedWork != loadedLife, "Test 6 Failed: Work and Life presets should be distinct")

// 验证当前模式切换与持久化
FilterPreferences.saveCurrentMode(.life)
assert(FilterPreferences.loadCurrentMode() == .life, "Test 6 Failed: Current mode should be life")
assert(FilterPreferences.loadExcludedIDs() == lifeExclusions, "Test 6 Failed: Default load should reflect current mode")

FilterPreferences.saveCurrentMode(.work)
assert(FilterPreferences.loadCurrentMode() == .work, "Test 6 Failed: Current mode should be work")
assert(FilterPreferences.loadExcludedIDs() == workExclusions, "Test 6 Failed: Default load should reflect current mode")

// 清理测试数据
FilterPreferences.resetPreferences()
print("✅ Test 6 Passed: AppMode & Dual Mode Presets Isolation & Persistence")

// Test 7: DateUtils.isWeekend
let calendar = DateUtils.calendar
var saturdayComps = DateComponents(year: 2026, month: 9, day: 12) // Saturday
var sundayComps = DateComponents(year: 2026, month: 9, day: 13)   // Sunday
var mondayComps = DateComponents(year: 2026, month: 9, day: 14)   // Monday
let sat = calendar.date(from: saturdayComps)!
let sun = calendar.date(from: sundayComps)!
let mon = calendar.date(from: mondayComps)!

assert(DateUtils.isWeekend(sat), "Test 7 Failed: Saturday should be weekend")
assert(DateUtils.isWeekend(sun), "Test 7 Failed: Sunday should be weekend")
assert(!DateUtils.isWeekend(mon), "Test 7 Failed: Monday should not be weekend")
print("✅ Test 7 Passed: DateUtils.isWeekend logic")

// Test 8: NaturalLanguageParser
let nlp = NaturalLanguageParser.shared
let res1 = nlp.parse("明天下午3点 团队周会 !!!")
assert(res1.cleanTitle == "团队周会", "Test 8 Failed: Expected '团队周会', got '\(res1.cleanTitle)'")
assert(res1.priority == 1, "Test 8 Failed: Expected priority 1, got \(res1.priority)")
assert(res1.hasSpecificTime, "Test 8 Failed: Expected hasSpecificTime == true")
assert(res1.parsedDate != nil, "Test 8 Failed: Expected parsedDate != nil")

let res2 = nlp.parse("买咖啡豆 !!")
assert(res2.cleanTitle == "买咖啡豆", "Test 8 Failed: Expected '买咖啡豆'")
assert(res2.priority == 5, "Test 8 Failed: Expected priority 5")
assert(res2.parsedDate == nil, "Test 8 Failed: Expected no date for '买咖啡豆'")

let res3 = nlp.parse("周六 户外徒步")
assert(res3.cleanTitle == "户外徒步", "Test 8 Failed: Expected '户外徒步'")
assert(res3.parsedDate != nil, "Test 8 Failed: Expected parsedDate for '周六'")
assert(!res3.hasSpecificTime, "Test 8 Failed: Expected hasSpecificTime == false for '周六'")
print("✅ Test 8 Passed: NaturalLanguageParser date, time, priority extraction")

// Test 9: Event overlap conflict detection logic
let eventAStart = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: sat)!
let eventAEnd = calendar.date(bySettingHour: 11, minute: 30, second: 0, of: sat)!
let eventBStart = calendar.date(bySettingHour: 11, minute: 0, second: 0, of: sat)!
let eventBEnd = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: sat)!
let eventCStart = calendar.date(bySettingHour: 14, minute: 0, second: 0, of: sat)!
let eventCEnd = calendar.date(bySettingHour: 15, minute: 0, second: 0, of: sat)!

func hasOverlap(s1: Date, e1: Date, s2: Date, e2: Date) -> Bool {
    s1 < e2 && e1 > s2
}

assert(hasOverlap(s1: eventAStart, e1: eventAEnd, s2: eventBStart, e2: eventBEnd), "Test 9 Failed: Event A and B should overlap")
assert(!hasOverlap(s1: eventAStart, e1: eventAEnd, s2: eventCStart, e2: eventCEnd), "Test 9 Failed: Event A and C should not overlap")
print("✅ Test 9 Passed: Event schedule conflict calculation")

// Test 10: Lunar calendar and month grid day formatting
var testOct1Comps = DateComponents(year: 2026, month: 10, day: 1)
var testOct5Comps = DateComponents(year: 2026, month: 10, day: 5)
var testOct10Comps = DateComponents(year: 2026, month: 10, day: 10)
let oct1Date = calendar.date(from: testOct1Comps)!
let oct5Date = calendar.date(from: testOct5Comps)!
let oct10Date = calendar.date(from: testOct10Comps)!

let oct1GridStr = DateUtils.formatMonthGridDayString(for: oct1Date)
assert(oct1GridStr == "10月1日", "Test 10 Failed: 10月1日 should format as '10月1日', got '\(oct1GridStr)'")
let oct5GridStr = DateUtils.formatMonthGridDayString(for: oct5Date)
assert(oct5GridStr == "5日", "Test 10 Failed: 10月5日 should format as '5日', got '\(oct5GridStr)'")

let oct5Lunar = DateUtils.lunarDayString(for: oct5Date)
assert(oct5Lunar == "廿五", "Test 10 Failed: 2026-10-05 lunar should be '廿五', got '\(oct5Lunar)'")
let oct10Lunar = DateUtils.lunarDayString(for: oct10Date)
assert(oct10Lunar == "九月", "Test 10 Failed: 2026-10-10 lunar 1st day of 9th month should be '九月', got '\(oct10Lunar)'")
print("✅ Test 10 Passed: Lunar date and month grid day number formatting ('\(oct5Lunar)', '\(oct10Lunar)', '\(oct1GridStr)')")

// Test 11: Default reminder list and calendar settings per mode
FilterPreferences.saveDefaultReminderListID("work-inbox-list", for: .work)
FilterPreferences.saveDefaultCalendarID("work-primary-cal", for: .work)
FilterPreferences.saveDefaultReminderListID("life-reminders-list", for: .life)
FilterPreferences.saveDefaultCalendarID("life-family-cal", for: .life)

assert(FilterPreferences.loadDefaultReminderListID(for: .work) == "work-inbox-list", "Test 11 Failed: Work default reminder list mismatch")
assert(FilterPreferences.loadDefaultCalendarID(for: .work) == "work-primary-cal", "Test 11 Failed: Work default calendar mismatch")
assert(FilterPreferences.loadDefaultReminderListID(for: .life) == "life-reminders-list", "Test 11 Failed: Life default reminder list mismatch")
assert(FilterPreferences.loadDefaultCalendarID(for: .life) == "life-family-cal", "Test 11 Failed: Life default calendar mismatch")

FilterPreferences.resetPreferences()
assert(FilterPreferences.loadDefaultReminderListID(for: .work) == nil, "Test 11 Failed: Reset should clear default reminder list")
print("✅ Test 11 Passed: Default reminder list and calendar settings per mode")

// Test 12: CalendarDataManager month items single source of truth & selectDate sync
let manager = CalendarDataManager.shared
let testOct15 = calendar.date(from: DateComponents(year: 2026, month: 10, day: 15))!
let mockEvent = UnifiedItem(
    id: "mock-oct-15-event",
    title: "10月15日 重要规划会议",
    type: .event,
    startDate: testOct15,
    endDate: testOct15.addingTimeInterval(3600),
    isAllDay: false
)
manager.monthItemsByDate[DateUtils.startOfDay(for: testOct15)] = [mockEvent]
let retrieved = manager.items(for: testOct15)
assert(retrieved.count == 1 && retrieved.first?.id == "mock-oct-15-event", "Test 12 Failed: items(for:) should immediately return items from monthItemsByDate without refresh")

manager.selectDate(testOct15)
assert(manager.selectedDate == DateUtils.startOfDay(for: testOct15), "Test 12 Failed: selectedDate should be updated")
assert(manager.agendaItems.count == 1 && manager.agendaItems.first?.id == "mock-oct-15-event", "Test 12 Failed: agendaItems should sync on selectDate without refresh")
print("✅ Test 12 Passed: Month items single source of truth & selectDate instantaneous sync")

// Test 13: Step 1 zero-allocation DateUtils formatting & UnifiedItem Equatable completeness
let sampleTime = calendar.date(from: DateComponents(year: 2026, month: 10, day: 5, hour: 9, minute: 5))!
let sampleTimeEnd = calendar.date(from: DateComponents(year: 2026, month: 10, day: 5, hour: 14, minute: 30))!
let sampleNextDay = calendar.date(from: DateComponents(year: 2026, month: 10, day: 6, hour: 10, minute: 0))!
assert(DateUtils.formatTime(sampleTime) == "09:05", "Test 13 Failed: formatTime expected 09:05")
assert(DateUtils.formatTimeRange(start: sampleTime, end: sampleTimeEnd, isAllDay: false) == "09:05 - 14:30", "Test 13 Failed: formatTimeRange same day")
assert(DateUtils.formatTimeRange(start: sampleTime, end: sampleNextDay, isAllDay: false) == "09:05 (跨天)", "Test 13 Failed: formatTimeRange cross day")
assert(DateUtils.formatTimeRange(start: sampleTime, end: sampleTimeEnd, isAllDay: true) == "全天", "Test 13 Failed: formatTimeRange all day")
assert(DateUtils.formatMonthHeader(sampleTime) == "2026年 10月", "Test 13 Failed: formatMonthHeader")
assert(DateUtils.formatMonthDay(sampleTime) == "10月5日", "Test 13 Failed: formatMonthDay")
assert(DateUtils.lunarDayString(for: sampleTime) == "廿五", "Test 13 Failed: lunar cache hit")

let itemA = UnifiedItem(id: "eq-1", title: "测试", type: .reminder, listID: "L1", listName: "工作", notes: "a")
let itemB = UnifiedItem(id: "eq-1", title: "测试", type: .reminder, listID: "L2", listName: "生活", notes: "a")
assert(itemA != itemB, "Test 13 Failed: UnifiedItem equality must detect listID/listName changes")
print("✅ Test 13 Passed: Zero-allocation DateUtils formatting & UnifiedItem Equatable completeness")

// Test 14: Step 2 MonthGridSnapshot 7-bit track allocation & cross-week spanning
let oct2026 = calendar.date(from: DateComponents(year: 2026, month: 10, day: 1))!
let oct2 = calendar.date(from: DateComponents(year: 2026, month: 10, day: 2))!
let oct6 = calendar.date(from: DateComponents(year: 2026, month: 10, day: 6))! // 跨越周日(10/4)->周一(10/5)
let oct3 = calendar.date(from: DateComponents(year: 2026, month: 10, day: 3))!
let spanEvent = UnifiedItem(id: "span-holiday", title: "国庆节连休", type: .event, startDate: oct2, endDate: oct6, isAllDay: true, listID: "work-cal")
let overlapEvent = UnifiedItem(id: "day-oct3", title: "10月3日值班", type: .event, startDate: oct3, endDate: oct3, isAllDay: true, listID: "work-cal")
var snapItems: [Date: [UnifiedItem]] = [:]
for d in [oct2, oct3, calendar.date(from: DateComponents(year: 2026, month: 10, day: 4))!,
          calendar.date(from: DateComponents(year: 2026, month: 10, day: 5))!, oct6] {
    snapItems[DateUtils.startOfDay(for: d)] = [spanEvent]
}
snapItems[DateUtils.startOfDay(for: oct3)]?.append(overlapEvent)
let snapshot = MonthGridSnapshot.build(for: oct2026, monthItemsByDate: snapItems)
assert(snapshot.weeks.count == 5, "Test 14 Failed: Oct 2026 should have 5 weeks, got \(snapshot.weeks.count)")
let w0Span = snapshot.weeks[0].items.first(where: { $0.item.id == "span-holiday" })
let w1Span = snapshot.weeks[1].items.first(where: { $0.item.id == "span-holiday" })
let w0Overlap = snapshot.weeks[0].items.first(where: { $0.item.id == "day-oct3" })
assert(w0Span != nil && w0Span!.isContinuesToNextWeek && !w0Span!.isContinuesFromPrevWeek, "Test 14 Failed: week 0 spanning flags")
assert(w1Span != nil && w1Span!.isContinuesFromPrevWeek && !w1Span!.isContinuesToNextWeek, "Test 14 Failed: week 1 spanning flags")
assert(w0Overlap != nil && w0Overlap!.trackIndex != w0Span!.trackIndex, "Test 14 Failed: overlapping items must occupy distinct tracks")
assert(w0Span!.bannerIconName == "star.fill", "Test 14 Failed: holiday banner icon precomputation")
print("✅ Test 14 Passed: MonthGridSnapshot 7-bit track allocation & cross-week spanning")

// Test 15: Step 2 zero-IPC mode switch & filter projection from memory snapshot
FilterPreferences.saveExcludedIDs(["life-cal", "life-list"], for: .work)
FilterPreferences.saveExcludedIDs(["work-cal", "work-list"], for: .life)
let workEvent = UnifiedItem(id: "w-ev", title: "工作评审", type: .event, startDate: testOct15, endDate: testOct15.addingTimeInterval(3600), listID: "work-cal", listName: "工作日历")
let lifeEvent = UnifiedItem(id: "l-ev", title: "家庭聚餐", type: .event, startDate: testOct15, endDate: testOct15.addingTimeInterval(3600), listID: "life-cal", listName: "生活日历")
let workTodo = UnifiedItem(id: "w-td", title: "整理 OKR #Q4", type: .reminder, startDate: nil, listID: "work-list", listName: "工作清单")
let lifeTodo = UnifiedItem(id: "l-td", title: "买鲜花", type: .reminder, startDate: nil, listID: "life-list", listName: "生活清单")
assert(workTodo.displayTitle == "整理 OKR", "Test 15 Failed: precomputed displayTitle should strip #tag")

manager.switchMode(to: .work)
manager.excludedCalendarIDs = ["life-cal", "life-list"]
manager.loadSnapshotForTesting(displayedMonth: oct2026, events: [workEvent, lifeEvent], incompleteReminders: [workTodo, lifeTodo])
let fetchCountBefore = manager.totalEventKitFetchCount
assert(manager.items(for: testOct15).map(\.id) == ["w-ev"], "Test 15 Failed: Work mode should only show work event")
assert(manager.backlogItems.map(\.id) == ["w-td"], "Test 15 Failed: Work mode should only show work backlog")

manager.switchMode(to: .life)
assert(manager.totalEventKitFetchCount == fetchCountBefore, "Test 15 Failed: Mode switch must trigger 0 EventKit fetches")
assert(manager.items(for: testOct15).map(\.id) == ["l-ev"], "Test 15 Failed: Life mode should instantaneously project life event")
assert(manager.backlogItems.map(\.id) == ["l-td"], "Test 15 Failed: Life mode should instantaneously project life backlog")
FilterPreferences.resetPreferences()
print("✅ Test 15 Passed: Zero-IPC Work/Life mode switch & memory snapshot projection")

// Test 16: Step 2 NaturalLanguageParser fast pre-check parity
let plainFast = nlp.parse("买一袋深烘咖啡豆")
assert(plainFast.parsedDate == nil && plainFast.cleanTitle == "买一袋深烘咖啡豆", "Test 16 Failed: plain text fast-path")
let engDate = nlp.parse("tomorrow 3pm architecture sync")
assert(engDate.parsedDate != nil && engDate.hasSpecificTime, "Test 16 Failed: English date should not be skipped by pre-check")
print("✅ Test 16 Passed: NaturalLanguageParser fast pre-check parity")

// Test 17: Step 3 GlobalSearchIndex UTF-8 memmem search, mode filtering & ranking parity
let searchToday = DateUtils.startOfDay(for: Date())
let nearFuture = DateUtils.addDays(1, to: searchToday)
let farFuture = DateUtils.addDays(30, to: searchToday)
let searchSamples = [
    UnifiedItem(id: "s-1", title: "Architecture Review Meeting", type: .event, startDate: farFuture, listID: "work-cal", listName: "工作日程", notes: "讨论缓存策略"),
    UnifiedItem(id: "s-2", title: "架构评审对齐", type: .event, startDate: nearFuture, listID: "work-cal", listName: "工作日程", notes: "review 性能数据"),
    UnifiedItem(id: "s-3", title: "已完成的 Review 会议", type: .reminder, startDate: searchToday, isCompleted: true, listID: "work-list", listName: "工作清单"),
    UnifiedItem(id: "s-4", title: "生活采购清单", type: .reminder, startDate: nil, listID: "life-list", listName: "生活清单", notes: "review 购物单"),
]
let gIndex = GlobalSearchIndex(items: searchSamples)
let reviewHits = gIndex.search(query: "REVIEW", allowedListIDs: ["work-cal", "work-list"], todayStart: searchToday)
// 预期：生活清单被过滤；未完成优先于已完成；离今天近的 s-2 排在 s-1 前面；已完成 s-3 排最后
assert(reviewHits.map(\.id) == ["s-2", "s-1", "s-3"], "Test 17 Failed: unexpected ranking/filtering: \(reviewHits.map(\.id))")
let notesHit = gIndex.search(query: "缓存策略", allowedListIDs: nil, todayStart: searchToday)
assert(notesHit.map(\.id) == ["s-1"], "Test 17 Failed: notes search mismatch")
let listNameHit = gIndex.search(query: "生活清单", allowedListIDs: nil, todayStart: searchToday)
assert(listNameHit.map(\.id) == ["s-4"], "Test 17 Failed: listName search mismatch")
print("✅ Test 17 Passed: GlobalSearchIndex UTF-8 search, mode filtering & ranking parity")

// Test 18: Continuous scroll week math & O(7) MonthGridSnapshot.buildWeek parity
let dec2026 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))! // Tuesday
let decFirstMonday = DateUtils.firstWeekStartOfMonth(for: dec2026)
assert(calendar.dateComponents([.year, .month, .day], from: decFirstMonday) == DateComponents(year: 2026, month: 11, day: 30), "Test 18 Failed: Dec 2026 first week Monday should be 2026-11-30")
let fourWeeksLater = DateUtils.addWeeks(4, to: decFirstMonday)
assert(DateUtils.weeksBetween(from: decFirstMonday, to: fourWeeksLater) == 4, "Test 18 Failed: weeksBetween forward should be 4")
assert(DateUtils.weeksBetween(from: fourWeeksLater, to: decFirstMonday) == -4, "Test 18 Failed: weeksBetween backward should be -4")
assert(DateUtils.yearMonthInt(for: dec2026) == 202612, "Test 18 Failed: yearMonthInt should be 202612")

let builtWeek = MonthGridSnapshot.buildWeek(startingAt: decFirstMonday, focusMonth: dec2026, monthItemsByDate: [:])
assert(builtWeek.days.count == 7, "Test 18 Failed: buildWeek must have 7 days")
assert(builtWeek.days[1].isFirstDayOfMonth && builtWeek.days[1].dayNumberString == "12月1日", "Test 18 Failed: Dec 1st metadata mismatch")
assert(!builtWeek.days[0].isWeekend && builtWeek.days[5].isWeekend && builtWeek.days[6].isWeekend, "Test 18 Failed: weekend column flags")
print("✅ Test 18 Passed: Continuous week offset math & O(7) buildWeek metadata")

// Test 19: Scroll sync isolation & Board projection (incomplete + completed)
FilterPreferences.saveExcludedIDs(["life-list"], for: .work)
let boardToday = DateUtils.startOfDay(for: Date())
let boardTomorrow = DateUtils.addDays(1, to: boardToday)
let boardYesterday = DateUtils.addDays(-1, to: boardToday)
let bOverdue = UnifiedItem(id: "b-over", title: "逾期任务", type: .reminder, startDate: boardYesterday, priority: 1, listID: "work-list", listName: "工作")
let bToday = UnifiedItem(id: "b-today", title: "今日任务", type: .reminder, startDate: boardToday, priority: 5, listID: "work-list", listName: "工作")
let bUpcoming = UnifiedItem(id: "b-up", title: "明日任务", type: .reminder, startDate: boardTomorrow, priority: 0, listID: "work-list", listName: "工作")
let bBacklog = UnifiedItem(id: "b-pool", title: "待排期任务", type: .reminder, startDate: nil, priority: 0, listID: "work-list", listName: "工作")
let bHidden = UnifiedItem(id: "b-life", title: "生活隐藏任务", type: .reminder, startDate: boardToday, listID: "life-list", listName: "生活")
let bDone = UnifiedItem(id: "b-done", title: "已完成任务", type: .reminder, startDate: boardToday, isCompleted: true, listID: "work-list", listName: "工作")

manager.switchMode(to: .work)
manager.excludedCalendarIDs = ["life-list"]
manager.loadSnapshotForTesting(
    displayedMonth: boardToday,
    events: [],
    incompleteReminders: [bUpcoming, bBacklog, bOverdue, bToday, bHidden],
    completedReminders: [bDone]
)
assert(manager.allActiveIncompleteReminders.map(\.id) == ["b-over", "b-today", "b-up", "b-pool"], "Test 19 Failed: board active incomplete sorting/filtering mismatch: \(manager.allActiveIncompleteReminders.map(\.id))")
assert(manager.recentCompletedReminders.map(\.id) == ["b-done"], "Test 19 Failed: board completed reminders mismatch")
let cachedWeekSnap = manager.weekSnapshot(for: boardToday)
assert(cachedWeekSnap.days.count == 7, "Test 19 Failed: weekSnapshot cache returned invalid week")

let reqBefore = manager.scrollRequestID
manager.syncDisplayedMonthFromScroll(DateUtils.addMonths(1, to: boardToday))
assert(manager.scrollRequestID == reqBefore, "Test 19 Failed: scroll sync must never emit scrollRequestID")
manager.navigateToMonth(DateUtils.addMonths(2, to: boardToday))
assert(manager.scrollRequestID != reqBefore, "Test 19 Failed: explicit navigateToMonth must emit scrollRequestID")
FilterPreferences.resetPreferences()
print("✅ Test 19 Passed: Scroll sync isolation, week cache & Board projections")

// Test 20: Linear Key normalization, Magpie baseURL normalization, AI JSON parsing & issue sorting
assert(LinearKeychainStore.normalizeAPIKey("  Bearer lin_api_abc123 \n") == "lin_api_abc123", "Test 20 Failed: API key normalization")
assert(LinearKeychainStore.normalizeAPIKey("lin_api_xyz") == "lin_api_xyz", "Test 20 Failed: plain API key normalization")
assert(MagpieLinearAIService.normalizedBaseURL("http://127.0.0.1:3425/v1/") == "http://127.0.0.1:3425", "Test 20 Failed: Magpie baseURL normalization")
assert(MagpieLinearAIService.normalizedBaseURL("") == "http://127.0.0.1:3425", "Test 20 Failed: Magpie default baseURL")

let stateBacklog = LinearWorkflowState(id: "st-backlog", name: "Backlog", type: "backlog", color: "#bec2c8", position: 1)
let stateTodo = LinearWorkflowState(id: "st-todo", name: "Todo", type: "unstarted", color: "#e2e2e2", position: 2)
let stateInProg = LinearWorkflowState(id: "st-prog", name: "In Progress", type: "started", color: "#f2c94c", position: 3)
let teamP = LinearTeam(id: "team-p", name: "Personal", key: "P", description: "日常工程项目", states: [stateBacklog, stateTodo, stateInProg])
let teamTRD = LinearTeam(id: "team-trd", name: "Trading", key: "TRD", description: "交易策略研究", states: [stateBacklog, stateTodo, stateInProg])
let projServ = LinearProject(id: "proj-serv", name: "ServHub", description: "服务管理", teamIds: ["team-p"])
let projOpt = LinearProject(id: "proj-opt", name: "A_Option", description: "ETF 期权研究", teamIds: ["team-trd"])
let linearSnap = LinearWorkspaceSnapshot(
    viewer: LinearViewer(id: "u-1", name: "Example User"),
    teams: [teamP, teamTRD],
    projects: [projServ, projOpt],
    issues: []
)

// 20a. 解析带 <think> 块和 ```json 围栏的 Issue 响应
let fencedIssueJSON = """
<think>分析归属到 A_Option</think>
```json
{
  "kind": "issue",
  "teamKey": "TRD",
  "projectName": "A_Option",
  "stateName": "Todo",
  "priority": 2,
  "title": "增加盘中波动率异常提醒",
  "description": "监控 50ETF 隐含波动率突增\\n- [ ] 设定阈值\\n- [ ] 接入 Bark 推送",
  "reasoning": "属于 ETF 期权监控范畴，归入 A_Option"
}
```
"""
let parsedIssue = try MagpieLinearAIService.parseDraft(from: fencedIssueJSON, snapshot: linearSnap)
assert(parsedIssue.kind == .issue, "Test 20a Failed: kind should be issue")
assert(parsedIssue.teamId == "team-trd", "Test 20a Failed: teamId mismatch")
assert(parsedIssue.projectId == "proj-opt", "Test 20a Failed: projectId mismatch")
assert(parsedIssue.stateId == "st-todo", "Test 20a Failed: stateId mismatch")
assert(parsedIssue.priority == 2, "Test 20a Failed: priority mismatch")
assert(parsedIssue.title == "增加盘中波动率异常提醒", "Test 20a Failed: title mismatch")

// 20b. 解析未立项交易灵感（projectName 为 null，自动回退 Backlog）
let ideaJSON = """
{
  "kind": "issue",
  "teamKey": "TRD",
  "projectName": null,
  "stateName": "UnknownState",
  "priority": 0,
  "title": "股指期货跨期价差思路",
  "description": "- [ ] 收集近远月基差数据",
  "reasoning": "未立项交易灵感进 Trading Backlog"
}
"""
let parsedIdea = try MagpieLinearAIService.parseDraft(from: ideaJSON, snapshot: linearSnap)
assert(parsedIdea.kind == .issue && parsedIdea.projectId == nil, "Test 20b Failed: unprojected idea should have nil projectId")
assert(parsedIdea.stateId == "st-backlog", "Test 20b Failed: unknown state should fallback to backlog")

// 20c. 解析新建 Project 响应（projectId 与 stateId 必须置空）
let projectJSON = """
{
  "kind": "project",
  "teamKey": "P",
  "projectName": "ShouldBeIgnored",
  "stateName": "Todo",
  "priority": 3,
  "title": "DuoLife_Sync",
  "description": "独立多端同步服务仓库",
  "reasoning": "明确要求新建独立项目"
}
"""
let parsedProj = try MagpieLinearAIService.parseDraft(from: projectJSON, snapshot: linearSnap)
assert(parsedProj.kind == .project && parsedProj.teamId == "team-p", "Test 20c Failed: project kind/team mismatch")
assert(parsedProj.projectId == nil && parsedProj.stateId == nil, "Test 20c Failed: project draft should clear projectId and stateId")

// 20d. Issue 排序校验（In Progress > Todo > Backlog，同状态下高优先级靠前）
let iBacklogHigh = LinearIssue(id: "i1", identifier: "P-1", title: "B", priority: 1, updatedAt: "2026-12-25T10:00:00Z", teamId: "team-p", state: stateBacklog)
let iTodoLow = LinearIssue(id: "i2", identifier: "P-2", title: "T-low", priority: 4, updatedAt: "2026-12-25T11:00:00Z", teamId: "team-p", state: stateTodo)
let iTodoHigh = LinearIssue(id: "i3", identifier: "P-3", title: "T-high", priority: 2, updatedAt: "2026-12-25T09:00:00Z", teamId: "team-p", state: stateTodo)
let iProgNone = LinearIssue(id: "i4", identifier: "P-4", title: "Prog", priority: 0, updatedAt: "2026-12-25T08:00:00Z", teamId: "team-p", state: stateInProg)
let sortedLinear = LinearDataManager.sortIssues([iBacklogHigh, iTodoLow, iTodoHigh, iProgNone])
assert(sortedLinear.map(\.id) == ["i4", "i3", "i2", "i1"], "Test 20d Failed: unexpected issue sort order: \(sortedLinear.map(\.id))")
print("✅ Test 20 Passed: Linear API key/URL normalization, Magpie AI draft parsing & issue sorting")

// Test 21: Zero startup Keychain IPC & in-memory Keychain cache (mock fetcher, never touches real Keychain)
LinearKeychainStore.resetCacheForTesting()
_ = LinearDataManager.shared.hasAPIKey
assert(LinearKeychainStore.totalKeychainReadCount == 0, "Test 21 Failed: LinearDataManager startup must not trigger Keychain IPC")
var loadedMockKey: String? = nil
for _ in 0..<10 {
    loadedMockKey = LinearKeychainStore.loadAPIKey(using: { "lin_api_mock_only" })
}
assert(loadedMockKey == "lin_api_mock_only", "Test 21 Failed: cached key mismatch")
assert(LinearKeychainStore.totalKeychainReadCount == 1, "Test 21 Failed: 10 consecutive Keychain reads must hit backend only once, got \(LinearKeychainStore.totalKeychainReadCount)")
LinearKeychainStore.resetCacheForTesting()
print("✅ Test 21 Passed: Zero startup Keychain IPC & 1-time memory cache (reads=1)")

// Test 22: Delta merge & in-memory showCompleted projection parity
let stateDone = LinearWorkflowState(id: "st-done", name: "Done", type: "completed", color: "#4cb782", position: 4)
let teamPFull = LinearTeam(id: "team-p", name: "Personal", key: "P", states: [stateBacklog, stateTodo, stateInProg, stateDone])
let baseSnap = LinearWorkspaceSnapshot(
    viewer: LinearViewer(id: "u-1", name: "Example User"),
    teams: [teamPFull],
    projects: [projServ],
    issues: [
        LinearIssue(id: "d-1", identifier: "P-10", title: "旧任务", priority: 2, updatedAt: "2026-12-24T10:00:00Z", teamId: "team-p", projectId: "proj-serv", state: stateTodo),
        LinearIssue(id: "d-2", identifier: "P-11", title: "已完成任务", priority: 0, updatedAt: "2026-12-24T09:00:00Z", teamId: "team-p", projectId: "proj-serv", state: stateDone)
    ],
    fetchedAt: Date(timeIntervalSince1970: 1_700_000_000),
    teamsSyncedAt: Date(timeIntervalSince1970: 1_700_000_000)
)
let mergedSnap = baseSnap.mergingDelta(
    projects: [projServ, LinearProject(id: "empty", name: "空项目", description: "", teamIds: ["team-p"])],
    updatedIssues: [
        LinearIssue(id: "d-1", identifier: "P-10", title: "旧任务(已推进)", priority: 2, updatedAt: "2026-12-25T10:00:00Z", teamId: "team-p", projectId: "proj-serv", state: stateInProg),
        LinearIssue(id: "d-3", identifier: "P-12", title: "增量新任务", priority: 1, updatedAt: "2026-12-25T11:00:00Z", teamId: "team-p", projectId: nil, state: stateBacklog)
    ],
    syncedAt: Date(timeIntervalSince1970: 1_700_000_500)
)
assert(mergedSnap.issues.count == 3, "Test 22 Failed: delta merge count mismatch")
assert(mergedSnap.teamsSyncedAt == baseSnap.teamsSyncedAt, "Test 22 Failed: delta merge should preserve teamsSyncedAt")
let activeSections = LinearDataManager.buildDisplaySections(from: mergedSnap, selectedTeamId: nil, showCompleted: false)
let allSections = LinearDataManager.buildDisplaySections(from: mergedSnap, selectedTeamId: nil, showCompleted: true)
assert(activeSections.first?.issueCount == 2, "Test 22 Failed: active projection should hide completed issue")
assert(allSections.first?.issueCount == 3, "Test 22 Failed: all projection should include completed issue")
assert(activeSections.first?.projectSections.count == 2, "Test 22 Failed: expected unassigned + ServHub project sections")
let openSections = LinearDataManager.buildDisplaySections(from: mergedSnap, selectedTeamId: nil, showCompleted: false, showAllProjects: true)
assert(activeSections.first?.projectCount == 1 && allSections.first?.projectCount == 1)
assert(openSections.first?.projectCount == 2 && openSections.first?.issueCount == 2)
assert(openSections.first?.projectSections.last?.projectId == "empty")
print("✅ Test 22 Passed: Delta merge & zero-network in-memory completed filter")

// Test 23: 100x CPU projection benchmark + SWR disk cache roundtrip (<10ms)
let benchProjects: [LinearProject] = (0..<20).map { idx in
    LinearProject(
        id: "bp-\(idx)",
        name: "Project_\(String(format: "%02d", idx))",
        description: "测试项目 \(idx)",
        color: "#5e6ad2",
        progress: Double(idx % 10) / 10.0,
        url: "https://linear.app/p/\(idx)",
        teamIds: ["team-p"]
    )
}
let benchIssues: [LinearIssue] = (0..<200).map { idx in
    let states = [stateBacklog, stateTodo, stateInProg, stateDone]
    let projectId: String? = (idx % 11 == 0) ? nil : "bp-\(idx % 20)"
    return LinearIssue(
        id: "bi-\(idx)",
        identifier: "P-\(idx + 100)",
        title: "压测任务标题 #\(idx)",
        description: "- [ ] 子项 A\n- [ ] 子项 B",
        priority: idx % 5,
        url: "https://linear.app/i/\(idx)",
        updatedAt: "2026-12-25T10:\(String(format: "%02d", idx % 60)):00Z",
        teamId: "team-p",
        projectId: projectId,
        state: states[idx % states.count]
    )
}
let benchSnap = LinearWorkspaceSnapshot(
    viewer: LinearViewer(id: "u-1", name: "Example User"),
    teams: [teamPFull],
    projects: benchProjects,
    issues: benchIssues
)

let clock = ContinuousClock()
// 1. 磁盘快照 SWR 写入 + 读取 + 投影构建耗时
let tmpCacheURL = FileManager.default.temporaryDirectory
    .appendingPathComponent("duolife_linear_bench_\(UUID().uuidString).json")
LinearDataManager.saveSnapshotToDisk(benchSnap, to: tmpCacheURL)
var loadedSnap: LinearWorkspaceSnapshot?
var precomputed: [LinearTeamSection] = []
let swrDuration = clock.measure {
    loadedSnap = LinearDataManager.loadSnapshotFromDisk(from: tmpCacheURL)
    if let loadedSnap {
        precomputed = LinearDataManager.buildDisplaySections(from: loadedSnap, selectedTeamId: nil, showCompleted: false)
    }
}
try? FileManager.default.removeItem(at: tmpCacheURL)
let swrMs = Double(swrDuration.components.seconds) * 1000.0 + Double(swrDuration.components.attoseconds) / 1e15
assert(loadedSnap?.issues.count == 200 && precomputed.first?.issueCount == 150, "Test 23 Failed: SWR disk snapshot parity mismatch")
assert(swrMs < 50.0, "Test 23 Failed: SWR disk load + projection unexpectedly slow: \(swrMs)ms")

// 2. 对比 200 次渲染：旧式 O(P log P * I log I) 实时过滤排序 vs 预计算投影直接读取
var naiveChecksum = 0
let naiveDuration = clock.measure {
    for _ in 0..<200 {
        let sortedProjects = benchProjects.sorted { lhs, rhs in
            let lCount = LinearDataManager.sortIssues(benchIssues.filter { !$0.state.isCompletedOrCanceled && $0.projectId == lhs.id }).count
            let rCount = LinearDataManager.sortIssues(benchIssues.filter { !$0.state.isCompletedOrCanceled && $0.projectId == rhs.id }).count
            if (lCount > 0) != (rCount > 0) { return lCount > 0 }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        for p in sortedProjects {
            let items = LinearDataManager.sortIssues(benchIssues.filter { !$0.state.isCompletedOrCanceled && $0.projectId == p.id })
            _ = Color.fromLinearHex(p.color)
            naiveChecksum += items.count
        }
    }
}

var projectedChecksum = 0
let projectedDuration = clock.measure {
    for _ in 0..<200 {
        for section in precomputed {
            for pSection in section.projectSections where pSection.projectId != nil {
                projectedChecksum += pSection.issues.count
            }
        }
    }
}

let naiveMs = Double(naiveDuration.components.seconds) * 1000.0 + Double(naiveDuration.components.attoseconds) / 1e15
let projectedMs = max(0.0001, Double(projectedDuration.components.seconds) * 1000.0 + Double(projectedDuration.components.attoseconds) / 1e15)
let speedup = naiveMs / projectedMs
assert(naiveChecksum == projectedChecksum, "Test 23 Failed: checksum mismatch (\(naiveChecksum) vs \(projectedChecksum))")
assert(speedup >= 100.0, "Test 23 Failed: expected >= 100x projection speedup, got \(String(format: "%.1f", speedup))x")
print(String(format: "✅ Test 23 Passed: SWR disk+projection=%.2fms | 200-render naive=%.2fms vs projected=%.4fms (%.0fx faster!)", swrMs, naiveMs, projectedMs, speedup))

// Test 24: Linear issue drag payload isolation & cross-team state mapping
let encodedPayload = LinearDataManager.encodeIssueDragPayload("issue-abc-123")
assert(LinearDataManager.decodeIssueDragPayload(encodedPayload) == "issue-abc-123", "Test 24 Failed: drag payload roundtrip mismatch")
assert(LinearDataManager.decodeIssueDragPayload("raw-reminder-uuid") == nil, "Test 24 Failed: non-Linear drag payload must be rejected")
assert(LinearDataManager.decodeIssueDragPayload("linear-issue:") == nil, "Test 24 Failed: empty Linear drag payload must be rejected")

let targetTrdBacklog = LinearWorkflowState(id: "trd-bl", name: "Backlog", type: "backlog", color: "#bec2c8", position: 1)
let targetTrdActive = LinearWorkflowState(id: "trd-ip", name: "In Progress", type: "started", color: "#f2c94c", position: 2)
let targetTrdTeam = LinearTeam(id: "team-trd", name: "Trading", key: "TRD", states: [targetTrdBacklog, targetTrdActive])
let sourceReviewState = LinearWorkflowState(id: "p-rev", name: "In Review", type: "started", color: "#26b5ce", position: 3)
let sourceCustomUnstarted = LinearWorkflowState(id: "p-custom", name: "Queued", type: "unstarted", color: "#e2e2e2", position: 2)
assert(LinearDataManager.resolveMappedState(from: sourceReviewState, to: targetTrdTeam)?.id == "trd-ip", "Test 24 Failed: cross-team state should map by workflow type")
assert(LinearDataManager.resolveMappedState(from: sourceCustomUnstarted, to: targetTrdTeam)?.id == "trd-bl", "Test 24 Failed: missing type should fallback to backlog")
let reassigned = iProgNone.withAssignment(teamId: "team-trd", projectId: "proj-opt", state: targetTrdActive)
assert(reassigned.teamId == "team-trd" && reassigned.projectId == "proj-opt" && reassigned.state.id == "trd-ip", "Test 24 Failed: withAssignment mismatch")
let unassigned = reassigned.withAssignment(teamId: "team-trd", projectId: nil, state: targetTrdBacklog)
assert(unassigned.projectId == nil, "Test 24 Failed: unassigning projectId to nil mismatch")
print("✅ Test 24 Passed: Linear drag payload isolation, cross-team state mapping & project reassignment")

// 月历拖选以起点格左上角为原点，周五拖至下周二及反向应一致。
let cellSize = CGSize(width: 100, height: 120)
func dragged(_ date: Date, _ column: Int, _ x: CGFloat, _ y: CGFloat) -> ClosedRange<Date> {
    MonthDaySelection.range(from: date, column: column, location: CGPoint(x: x, y: y), cellSize: cellSize)
}
let forwardDays = dragged(oct2, 4, -250, 130)
assert(forwardDays == oct2...oct6)
assert(dragged(oct6, 1, 350, -1) == forwardDays)
assert(dragged(oct2, 4, 99, 119) == oct2...oct2)
assert(dragged(oct2, 4, 100, 0) == oct2...oct3)
assert(dragged(oct2026, 3, -1, 40).lowerBound == calendar.date(from: DateComponents(year: 2026, month: 9, day: 30))!)
let exclusiveEnd = MonthDaySelection.exclusiveEnd(after: forwardDays.upperBound)
assert(exclusiveEnd == calendar.date(from: DateComponents(year: 2026, month: 10, day: 7))!)
assert(MonthDaySelection.lastDay(start: oct2, end: exclusiveEnd) == oct6)
assert(MonthDaySelection.lastDay(start: oct2, end: oct3) == oct2)
assert(MonthDaySelection.lastDay(start: oct2, end: oct2) == oct2)
var draggedEvent = spanEvent
draggedEvent.endDate = exclusiveEnd
let draggedGrid = MonthGridSnapshot.build(for: oct2026, monthItemsByDate: [oct2: [draggedEvent], oct6: [draggedEvent]])
assert(draggedGrid.weeks[0].items.first?.span == 3)
assert(draggedGrid.weeks[1].items.first?.span == 2)
print("✅ 测试 25 通过，月历正反向拖选、跨周跨月、全天结束边界与跨周显示正确")

// 左右手柄只改变各自端点，全天日程的右端是包含在内的最后一天。
let september30 = DateUtils.addDays(-1, to: oct2026)
let extendedLeft = MonthDaySelection.resized(draggedEvent, endpoint: .start, to: september30)
assert(extendedLeft == DateInterval(start: september30, end: exclusiveEnd))
let narrowedLeft = MonthDaySelection.resized(draggedEvent, endpoint: .start, to: oct6)
assert(narrowedLeft == DateInterval(start: oct6, end: exclusiveEnd))
let narrowedRight = MonthDaySelection.resized(draggedEvent, endpoint: .end, to: oct2)
assert(narrowedRight == DateInterval(start: oct2, end: oct3))
let extendedRight = MonthDaySelection.resized(draggedEvent, endpoint: .end, to: exclusiveEnd)
assert(extendedRight == DateInterval(start: oct2, end: DateUtils.addDays(1, to: exclusiveEnd)))
assert(MonthDaySelection.resized(draggedEvent, endpoint: .end, to: oct2026) == nil)
assert(MonthDaySelection.resized(draggedEvent, endpoint: .start, to: exclusiveEnd) == nil)
assert(MonthDaySelection.resized(workTodo, endpoint: .start, to: oct6) == nil)
var timedSpan = draggedEvent
timedSpan.isAllDay = false
timedSpan.startDate = oct2.addingTimeInterval(17 * 3600)
timedSpan.endDate = oct6.addingTimeInterval(9 * 3600 + 15 * 60)
let shiftedEnd = MonthDaySelection.resized(timedSpan, endpoint: .end, to: oct3)
assert(shiftedEnd?.start == timedSpan.startDate && shiftedEnd?.end == oct3.addingTimeInterval(9 * 3600 + 15 * 60))
assert(MonthDaySelection.resized(timedSpan, endpoint: .start, to: oct6) == nil)
print("✅ 测试 26 通过，跨月伸缩、单日边界、反向越界与时分保留正确")

// 右端落在周五格的任意位置，都应显示到周五，周六零点为内部区间上界。
let mondayOfOct2 = DateUtils.startOfWeek(for: oct2)
var edgeEvent = draggedEvent
edgeEvent.startDate = mondayOfOct2
for x: CGFloat in [400, 450, 499.99, 500] {
    let hitDay = dragged(mondayOfOct2, 0, x, 34).upperBound
    let expectedDay = x < 500 ? oct2 : oct3
    let resized = MonthDaySelection.resized(edgeEvent, endpoint: .end, to: hitDay)!
    assert(resized.start == mondayOfOct2 && resized.end == DateUtils.addDays(1, to: expectedDay))
    var saved = edgeEvent
    saved.endDate = resized.end
    let row = MonthGridSnapshot.buildWeek(startingAt: mondayOfOct2, focusMonth: oct2026,
                                           monthItemsByDate: [mondayOfOct2: [saved]])
    assert(row.items.first?.span == (x < 500 ? 5 : 6))
    assert(MonthDaySelection.lastDay(start: resized.start, end: resized.end) == expectedDay)
}
print("✅ 测试 27 通过，右端落点、全天存储边界与月历显示一致")

// 使用真实 EKEvent 的日期归一化行为，不申请日历权限、不保存。
let testEventStore = EKEventStore()
let nativeEvent = EKEvent(eventStore: testEventStore)
nativeEvent.isAllDay = true
nativeEvent.startDate = oct2
nativeEvent.endDate = MonthDaySelection.eventKitEnd(start: oct2, end: exclusiveEnd, isAllDay: true)
assert(nativeEvent.endDate == DateUtils.endOfDay(for: oct6))
var nativeItem = draggedEvent
for dayNumber in [4, 5, 5, 2] {
    nativeItem.endDate = nativeEvent.endDate
    let target = calendar.date(from: DateComponents(year: 2026, month: 10, day: dayNumber))!
    let interval = MonthDaySelection.resized(nativeItem, endpoint: .end, to: target)!
    nativeEvent.endDate = MonthDaySelection.eventKitEnd(start: interval.start, end: interval.end, isAllDay: true)
    assert(nativeEvent.startDate == oct2 && nativeEvent.endDate == DateUtils.endOfDay(for: target))
    nativeItem.endDate = nativeEvent.endDate
    let grid = MonthGridSnapshot.build(for: oct2026, monthItemsByDate: [oct2: [nativeItem]])
    assert(grid.weeks.flatMap(\.items).reduce(0) { $0 + $1.span } == dayNumber - 1)
}
assert(MonthDaySelection.eventKitEnd(start: oct2, end: oct3, isAllDay: false) == oct3)
print("✅ 测试 28 通过，EventKit 全天结束日期缩到 4 日、延到 5 日、重复落点及缩为单日均正确")

// 测试 29: 重复规则模型、中文摘要、真实 EKRecurrenceRule 双向映射与系统复杂规则保护
let dailyRec = RecurrenceConfig.fromPreset(.daily)!
assert(dailyRec.matchedPreset == .daily && dailyRec.summaryText == "每天", "Test 29 Failed: daily preset mismatch")
let workdayRec = RecurrenceConfig.fromPreset(.weekdays)!
assert(workdayRec.matchedPreset == .weekdays && workdayRec.summaryText == "每个工作日", "Test 29 Failed: weekdays preset mismatch")
let customRec = RecurrenceConfig(
    frequency: .weekly,
    interval: 2,
    weekdays: [.monday, .wednesday, .friday],
    endCondition: .occurrenceCount(6)
)
assert(customRec.matchedPreset == .custom && customRec.summaryText == "每 2 周的周一、三、五，共 6 次", "Test 29 Failed: custom summary got '\(customRec.summaryText)'")

let recEvent = EKEvent(eventStore: testEventStore)
RecurrenceConfig.apply(customRec, to: recEvent)
assert(recEvent.recurrenceRules?.count == 1, "Test 29 Failed: EKEvent should receive 1 recurrence rule")
let roundtrippedRec = RecurrenceConfig(ekRule: recEvent.recurrenceRules!.first!)
assert(roundtrippedRec == customRec, "Test 29 Failed: EKRecurrenceRule roundtrip mismatch: \(roundtrippedRec)")

let untilRec = RecurrenceConfig(frequency: .monthly, interval: 1, endCondition: .untilDate(oct6))
let untilRule = untilRec.toEKRecurrenceRule()
let roundtrippedUntil = RecurrenceConfig(ekRule: untilRule)
assert(roundtrippedUntil.frequency == .monthly && roundtrippedUntil.interval == 1, "Test 29 Failed: untilDate freq/interval mismatch")
if case .untilDate(let d) = roundtrippedUntil.endCondition {
    assert(DateUtils.isSameDay(d, oct6), "Test 29 Failed: untilDate mismatch")
} else {
    assertionFailure("Test 29 Failed: expected untilDate endCondition")
}

// 保护系统高级复杂规则（如每月最后一个工作日）不被简化覆盖
let complexEKRule = EKRecurrenceRule(
    recurrenceWith: .monthly,
    interval: 1,
    daysOfTheWeek: [EKRecurrenceDayOfWeek(.monday, weekNumber: -1)],
    daysOfTheMonth: nil,
    monthsOfTheYear: nil,
    weeksOfTheYear: nil,
    daysOfTheYear: nil,
    setPositions: nil,
    end: nil
)
recEvent.recurrenceRules = [complexEKRule]
let parsedComplex = RecurrenceConfig(ekRule: recEvent.recurrenceRules!.first!)
assert(parsedComplex.isComplexExternalRule, "Test 29 Failed: Nth weekday monthly rule must be flagged complex")
RecurrenceConfig.apply(parsedComplex, to: recEvent)
assert(recEvent.recurrenceRules?.first?.daysOfTheWeek?.first?.weekNumber == -1, "Test 29 Failed: complex external rule must remain untouched")
RecurrenceConfig.apply(nil, to: recEvent)
assert(recEvent.recurrenceRules == nil || recEvent.recurrenceRules!.isEmpty, "Test 29 Failed: clearing recurrence failed")
print("✅ 测试 29 通过，重复规则预设、自定义星期/结束条件、EKRecurrenceRule 往返与复杂规则保护正确")

// 测试 30: 位置/地理围栏 EventKit 往返（EKEvent + EKReminder 保留时间闹钟）与全局搜索索引
let geoEvent = EKEvent(eventStore: testEventStore)
let officeLoc = ItemLocation(title: "陆家嘴金融中心", latitude: 31.2397, longitude: 121.4998, radius: 150, proximity: .enter)
ItemLocation.apply(officeLoc, to: geoEvent)
let readEventLoc = ItemLocation.from(event: geoEvent)
assert(readEventLoc != nil && readEventLoc!.title == "陆家嘴金融中心" && readEventLoc!.proximity == .none, "Test 30 Failed: EKEvent location readback mismatch")
assert(abs((readEventLoc!.latitude ?? 0) - 31.2397) < 0.0001 && abs((readEventLoc!.longitude ?? 0) - 121.4998) < 0.0001, "Test 30 Failed: EKEvent coordinates mismatch")

let plainEventLoc = ItemLocation(title: "3号会议室")
ItemLocation.apply(plainEventLoc, to: geoEvent)
let readPlainEventLoc = ItemLocation.from(event: geoEvent)
assert(readPlainEventLoc?.title == "3号会议室" && readPlainEventLoc?.hasCoordinates == false, "Test 30 Failed: plain EKEvent location mismatch")
ItemLocation.apply(nil, to: geoEvent)
assert(ItemLocation.from(event: geoEvent) == nil, "Test 30 Failed: clearing EKEvent location failed")

// 提醒事项：保留既有按时间提醒闹钟，同时读写地理围栏闹钟
let geoReminder = EKReminder(eventStore: testEventStore)
let timedAlarmDate = oct5Date.addingTimeInterval(9 * 3600)
geoReminder.addAlarm(EKAlarm(absoluteDate: timedAlarmDate))
let storeLoc = ItemLocation(title: "山姆会员店", latitude: 31.2012, longitude: 121.6015, radius: 200, proximity: .enter)
ItemLocation.apply(storeLoc, to: geoReminder)
assert(geoReminder.alarms?.count == 2, "Test 30 Failed: EKReminder should preserve timed alarm alongside geofence alarm, got \(geoReminder.alarms?.count ?? 0)")
let readRemLoc = ItemLocation.from(reminder: geoReminder)
assert(readRemLoc != nil && readRemLoc!.title == "山姆会员店" && readRemLoc!.proximity == .enter && readRemLoc!.radius == 200, "Test 30 Failed: EKReminder geofence readback mismatch")
assert(readRemLoc!.displayText == "到达 山姆会员店", "Test 30 Failed: geofence displayText mismatch")

// 切换为离开时 + 500米，再清除位置，原有时间闹钟必须始终完好
let leaveLoc = ItemLocation(title: "公司", latitude: 31.2304, longitude: 121.4737, radius: 500, proximity: .leave)
ItemLocation.apply(leaveLoc, to: geoReminder)
assert(geoReminder.alarms?.count == 2, "Test 30 Failed: updating geofence must not duplicate alarms")
assert(ItemLocation.from(reminder: geoReminder)?.displayText == "离开 公司", "Test 30 Failed: leave geofence displayText mismatch")
ItemLocation.apply(nil, to: geoReminder)
assert(ItemLocation.from(reminder: geoReminder) == nil, "Test 30 Failed: clearing reminder location failed")
assert(geoReminder.alarms?.count == 1 && geoReminder.alarms?.first?.absoluteDate == timedAlarmDate, "Test 30 Failed: timed alarm must remain after clearing geofence")

// UnifiedItem Equatable 与 GlobalSearchIndex 地点检索
let locItemA = UnifiedItem(id: "loc-1", title: "买牛奶", type: .reminder, recurrence: dailyRec, location: storeLoc)
let locItemB = UnifiedItem(id: "loc-1", title: "买牛奶", type: .reminder, recurrence: dailyRec, location: leaveLoc)
assert(locItemA != locItemB, "Test 30 Failed: UnifiedItem equality must detect location changes")
assert(locItemA.isRecurring, "Test 30 Failed: UnifiedItem with recurrence should set isRecurring = true")
let locSearchIndex = GlobalSearchIndex(items: [locItemA])
assert(locSearchIndex.search(query: "山姆会员店").map(\.id) == ["loc-1"], "Test 30 Failed: GlobalSearchIndex should match location title")
print("✅ 测试 30 通过，日历与提醒事项位置/地理围栏 EventKit 往返、时间闹钟保留及地点搜索正确")

print("==> ALL DUOLIFE CORE UNIT TESTS PASSED SUCCESSFULLY! 🎉")
