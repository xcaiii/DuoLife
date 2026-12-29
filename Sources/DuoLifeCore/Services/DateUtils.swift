import Foundation
import os

public struct DateUtils {
    private struct CacheState: Sendable {
        var calendar: Calendar
        var chineseCalendar: Calendar
        var lunarCache: [Int: String] = [:]

        static func makeDefault() -> CacheState {
            var cal = Calendar.current
            cal.firstWeekday = 2 // 星期一作为每周第一天
            return CacheState(
                calendar: cal,
                chineseCalendar: Calendar(identifier: .chinese),
                lunarCache: [:]
            )
        }
    }

    private static let cacheLock: OSAllocatedUnfairLock<CacheState> = {
        let lock = OSAllocatedUnfairLock(initialState: CacheState.makeDefault())
        let reset: @Sendable (Notification) -> Void = { _ in
            lock.withLock { state in
                state = CacheState.makeDefault()
            }
        }
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: nil, using: reset)
        NotificationCenter.default.addObserver(forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: nil, using: reset)
        return lock
    }()

    public static var calendar: Calendar {
        cacheLock.withLock { $0.calendar }
    }

    public static func startOfDay(for date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    public static func endOfDay(for date: Date) -> Date {
        let cal = calendar
        var components = DateComponents()
        components.day = 1
        components.second = -1
        return cal.date(byAdding: components, to: cal.startOfDay(for: date)) ?? date
    }

    public static func isSameDay(_ date1: Date?, _ date2: Date?) -> Bool {
        guard let d1 = date1, let d2 = date2 else { return false }
        return calendar.isDate(d1, inSameDayAs: d2)
    }

    public static func isToday(_ date: Date) -> Bool {
        calendar.isDateInToday(date)
    }

    public static func isTomorrow(_ date: Date) -> Bool {
        calendar.isDateInTomorrow(date)
    }

    public static func isWeekend(_ date: Date) -> Bool {
        calendar.isDateInWeekend(date)
    }

    public static func addDays(_ days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    public static func addMonths(_ months: Int, to date: Date) -> Date {
        calendar.date(byAdding: .month, value: months, to: date) ?? date
    }

    public static func addWeeks(_ weeks: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: weeks * 7, to: date) ?? date
    }

    /// 获取该日期所在周的周一 00:00
    public static func startOfWeek(for date: Date) -> Date {
        let cal = calendar
        let dayStart = cal.startOfDay(for: date)
        let weekday = cal.component(.weekday, from: dayStart)
        let offset = (weekday - cal.firstWeekday + 7) % 7
        return cal.date(byAdding: .day, value: -offset, to: dayStart) ?? dayStart
    }

    /// 获取某月第一天所在周的周一 00:00
    public static func firstWeekStartOfMonth(for monthDate: Date) -> Date {
        startOfWeek(for: startOfMonth(for: monthDate))
    }

    /// 计算两个周一之间的整数周偏移（采用日历日差，避免夏令时 23h/25h 偏移误差）
    public static func weeksBetween(from startWeek: Date, to targetWeek: Date) -> Int {
        let cal = calendar
        let s = cal.startOfDay(for: startWeek)
        let t = cal.startOfDay(for: targetWeek)
        let days = cal.dateComponents([.day], from: s, to: t).day ?? 0
        return Int(floor(Double(days) / 7.0))
    }

    /// 零分配年月整数标识 (如 202612)
    public static func yearMonthInt(for date: Date) -> Int {
        let c = calendar.dateComponents([.year, .month], from: date)
        return (c.year ?? 0) * 100 + (c.month ?? 0)
    }

    public static func startOfMonth(for date: Date) -> Date {
        let cal = calendar
        let components = cal.dateComponents([.year, .month], from: date)
        return cal.date(from: components) ?? date
    }

    public static func weekOfYear(for date: Date) -> Int {
        calendar.component(.weekOfYear, from: date)
    }

    public static func isCurrentWeek(_ date: Date) -> Bool {
        calendar.isDate(date, equalTo: Date(), toGranularity: .weekOfYear)
    }

    public static func endOfMonth(for date: Date) -> Date {
        let cal = calendar
        let comps = cal.dateComponents([.year, .month], from: date)
        let start = cal.date(from: comps) ?? date
        guard let nextMonth = cal.date(byAdding: .month, value: 1, to: start) else { return date }
        return cal.date(byAdding: .second, value: -1, to: nextMonth) ?? date
    }

    /// 获取某个月在 7 列网格中展示的所有日期单元格（包含周一开头的补齐天数）
    public static func daysInMonthGrid(for monthDate: Date) -> [Date] {
        let cal = calendar
        let startComps = cal.dateComponents([.year, .month], from: monthDate)
        let monthStart = cal.date(from: startComps) ?? monthDate
        guard let monthRange = cal.range(of: .day, in: .month, for: monthDate) else { return [] }

        // 获取该月第一天是周几 (1: 周日, 2: 周一 ... 7: 周六)
        let firstWeekday = cal.component(.weekday, from: monthStart)
        let leadingDays = (firstWeekday - cal.firstWeekday + 7) % 7

        let totalDaysBeforeTrailing = leadingDays + monthRange.count
        let remainder = totalDaysBeforeTrailing % 7
        let trailingDays = remainder == 0 ? 0 : (7 - remainder)
        let totalCount = totalDaysBeforeTrailing + trailingDays

        var gridDates: [Date] = []
        gridDates.reserveCapacity(totalCount)

        for offset in -leadingDays..<(monthRange.count + trailingDays) {
            if let date = cal.date(byAdding: .day, value: offset, to: monthStart) {
                gridDates.append(date)
            }
        }

        return gridDates
    }

    // MARK: - 零 DateFormatter 格式化辅助

    private static let weekdayNames = ["", "星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"]

    public static func formatMonthHeader(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month], from: date)
        return "\(c.year ?? 0)年 \(c.month ?? 0)月"
    }

    public static func formatMonthDay(_ date: Date) -> String {
        let c = calendar.dateComponents([.month, .day], from: date)
        return "\(c.month ?? 0)月\(c.day ?? 0)日"
    }

    public static func formatDayHeader(_ date: Date) -> String {
        let cal = calendar
        let c = cal.dateComponents([.month, .day, .weekday], from: date)
        let wdIdx = c.weekday ?? 0
        let wd = (wdIdx >= 1 && wdIdx < weekdayNames.count) ? weekdayNames[wdIdx] : ""
        let dateStr = "\(c.month ?? 0)月\(c.day ?? 0)日 \(wd)"

        if cal.isDateInToday(date) {
            return "今天 \(dateStr)"
        } else if cal.isDateInTomorrow(date) {
            return "明天 \(dateStr)"
        } else {
            return dateStr
        }
    }

    public static func formatTimeRange(start: Date?, end: Date?, isAllDay: Bool) -> String {
        if isAllDay {
            return "全天"
        }
        guard let start = start else { return "" }
        let cal = calendar
        let startStr = formatTime(start, calendar: cal)

        if let end = end {
            if !cal.isDate(start, inSameDayAs: end) {
                return "\(startStr) (跨天)"
            }
            return "\(startStr) - \(formatTime(end, calendar: cal))"
        }
        return startStr
    }

    public static func formatTime(_ date: Date) -> String {
        formatTime(date, calendar: calendar)
    }

    @inline(__always)
    private static func formatTime(_ date: Date, calendar cal: Calendar) -> String {
        let c = cal.dateComponents([.hour, .minute], from: date)
        let h = c.hour ?? 0
        let m = c.minute ?? 0
        return "\(h < 10 ? "0" : "")\(h):\(m < 10 ? "0" : "")\(m)"
    }

    // MARK: - 农历与月视图展示辅助

    private static let lunarDayNames = [
        "",
        "初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
        "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
        "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"
    ]

    private static let lunarMonthNames = [
        "",
        "正月", "二月", "三月", "四月", "五月", "六月",
        "七月", "八月", "九月", "十月", "冬月", "腊月"
    ]

    /// 获取日期的农历日名称（如 "初二"、"廿五"，农历初一则显示月份如 "九月"、"正月"）
    public static func lunarDayString(for date: Date) -> String {
        cacheLock.withLock { state in
            let gc = state.calendar.dateComponents([.year, .month, .day], from: date)
            let key = (gc.year ?? 0) * 10000 + (gc.month ?? 0) * 100 + (gc.day ?? 0)
            if let cached = state.lunarCache[key] {
                return cached
            }
            let lc = state.chineseCalendar.dateComponents([.month, .day], from: date)
            let day = lc.day ?? 1
            let month = lc.month ?? 1
            let result: String
            if day == 1 {
                result = (month >= 1 && month < lunarMonthNames.count) ? lunarMonthNames[month] : "初一"
            } else {
                result = (day >= 1 && day < lunarDayNames.count) ? lunarDayNames[day] : "\(day)"
            }
            if state.lunarCache.count > 2048 {
                state.lunarCache.removeAll(keepingCapacity: true)
            }
            state.lunarCache[key] = result
            return result
        }
    }

    /// 月视图格子的公历日号文字：如果该日是当月 1 号（无论哪个月），显示 "M月1日"，否则显示 "d日"
    public static func formatMonthGridDayString(for date: Date) -> String {
        let c = calendar.dateComponents([.month, .day], from: date)
        let day = c.day ?? 1
        if day == 1 {
            return "\(c.month ?? 1)月1日"
        }
        return "\(day)日"
    }
}
