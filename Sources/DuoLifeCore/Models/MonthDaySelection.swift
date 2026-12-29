import Foundation

public enum MonthDaySelection {
    // 拖动坐标相对于起点格，向左或向上越界时需要向下取整。
    public static func range(from day: Date, column: Int, location: CGPoint,
                             cellSize: CGSize) -> ClosedRange<Date> {
        let other = targetDay(from: day, column: column, location: location, cellSize: cellSize)
        return min(day, other)...max(day, other)
    }

    static func targetDay(from day: Date, column: Int, location: CGPoint, cellSize: CGSize) -> Date {
        let row = Int(floor(location.y / cellSize.height))
        let target = min(6, max(0, column + Int(floor(location.x / cellSize.width))))
        return DateUtils.addDays(row * 7 + target - column, to: day)
    }

    public enum Endpoint { case start, end }

    // 定时日程只移动日期，保留本地钟点。越过另一端或造成零时长时不保存。
    public static func resized(_ item: UnifiedItem, endpoint: Endpoint, to day: Date) -> DateInterval? {
        guard item.type == .event, let start = item.startDate, let end = item.endDate else { return nil }
        let cal = DateUtils.calendar
        let target = cal.startOfDay(for: day)
        let original = endpoint == .start ? start : end
        let moved: Date
        if item.isAllDay {
            moved = endpoint == .start ? target : exclusiveEnd(after: target)
        } else {
            let delta = cal.dateComponents([.day], from: cal.startOfDay(for: original), to: target).day ?? 0
            moved = DateUtils.addDays(delta, to: original)
            guard cal.isDate(moved, inSameDayAs: target) else { return nil }
        }
        let lower = endpoint == .start ? moved : start
        let upper = endpoint == .end ? moved : end
        guard lower < upper else { return nil }
        return DateInterval(start: lower, end: upper)
    }

    // 内部区间使用次日零点作为排他上界。
    public static func exclusiveEnd(after lastDay: Date) -> Date {
        DateUtils.addDays(1, to: DateUtils.startOfDay(for: lastDay))
    }

    // macOS 的全天 EKEvent 会把传入日期扩展至当晚，不能直接写入次日零点。
    public static func eventKitEnd(start: Date, end: Date, isAllDay: Bool) -> Date {
        guard isAllDay else { return end }
        return DateUtils.endOfDay(for: lastDay(start: start, end: end))
    }

    public static func lastDay(start: Date, end: Date) -> Date {
        let day = DateUtils.startOfDay(for: end)
        return max(DateUtils.startOfDay(for: start), end == day ? DateUtils.addDays(-1, to: day) : day)
    }
}
