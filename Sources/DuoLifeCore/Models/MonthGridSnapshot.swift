import Foundation
import SwiftUI

/// 月历单日静态元数据（切月/数据变更时一次性预计算，拖拽与点选零重算）
public struct MonthDayCellMeta: Identifiable, Equatable, Sendable {
    public var id: Date { dayKey }
    public let date: Date
    public let dayKey: Date
    public let yearMonthInt: Int
    public let dayNumberString: String
    public let lunarString: String
    public let isCurrentMonth: Bool
    public let isToday: Bool
    public let isFirstDayOfMonth: Bool
    public let isWeekend: Bool

    public init(
        date: Date,
        dayKey: Date,
        yearMonthInt: Int = 0,
        dayNumberString: String,
        lunarString: String,
        isCurrentMonth: Bool,
        isToday: Bool,
        isFirstDayOfMonth: Bool = false,
        isWeekend: Bool = false
    ) {
        self.date = date
        self.dayKey = dayKey
        self.yearMonthInt = yearMonthInt
        self.dayNumberString = dayNumberString
        self.lunarString = lunarString
        self.isCurrentMonth = isCurrentMonth
        self.isToday = isToday
        self.isFirstDayOfMonth = isFirstDayOfMonth
        self.isWeekend = isWeekend
    }
}

/// 单周行内已分配好轨道的事项（预计算起止列、跨度、轨道索引与展示元数据）
public struct MonthWeekLayoutItem: Identifiable, Equatable, Sendable {
    public var id: String { "\(item.id)-\(startCol)-\(span)" }
    public let item: UnifiedItem
    public let startCol: Int
    public let span: Int
    public let trackIndex: Int
    public let isSpanningBanner: Bool
    public let isContinuesFromPrevWeek: Bool
    public let isContinuesToNextWeek: Bool
    public let bannerIconName: String?

    public init(
        item: UnifiedItem,
        startCol: Int,
        span: Int,
        trackIndex: Int,
        isSpanningBanner: Bool,
        isContinuesFromPrevWeek: Bool,
        isContinuesToNextWeek: Bool,
        bannerIconName: String?
    ) {
        self.item = item
        self.startCol = startCol
        self.span = span
        self.trackIndex = trackIndex
        self.isSpanningBanner = isSpanningBanner
        self.isContinuesFromPrevWeek = isContinuesFromPrevWeek
        self.isContinuesToNextWeek = isContinuesToNextWeek
        self.bannerIconName = bannerIconName
    }
}

/// 单周行完整快照（Equatable，支持 SwiftUI 精准跳过未变化周的重绘）
public struct MonthWeekSnapshot: Identifiable, Equatable, Sendable {
    public let id: Int
    /// 该周周一 00:00，作为连续虚拟滚动视图的稳定锚点
    public let weekStartDate: Date
    public let days: [MonthDayCellMeta]
    public let items: [MonthWeekLayoutItem]
    /// 每一列（0...6）出现的总事项数，用于 O(1) 判断是否溢出
    public let columnItemCounts: [Int]

    public init(
        id: Int,
        weekStartDate: Date? = nil,
        days: [MonthDayCellMeta],
        items: [MonthWeekLayoutItem],
        columnItemCounts: [Int]
    ) {
        self.id = id
        self.weekStartDate = weekStartDate ?? days.first?.dayKey ?? DateUtils.startOfWeek(for: Date())
        self.days = days
        self.items = items
        self.columnItemCounts = columnItemCounts
    }

    /// 给定当前高度可容纳的最大轨道数，O(N) 极轻量计算各列 "+N 更多" 折叠数（不触碰日期/轨道分配）
    public func moreCounts(maxVisibleTracks: Int) -> [Int: Int] {
        var result: [Int: Int] = [:]
        for col in 0..<7 {
            guard columnItemCounts[col] > maxVisibleTracks else { continue }
            var overflow = 0
            for item in items where item.trackIndex >= (maxVisibleTracks - 1) {
                if item.startCol <= col && col < (item.startCol + item.span) {
                    overflow += 1
                }
            }
            if overflow > 0 {
                result[col] = overflow
            }
        }
        return result
    }
}

/// 整月网格快照：数据更新或切月时构建一次，拖拽分栏/点击日期零重算
public struct MonthGridSnapshot: Equatable, Sendable {
    public let displayedMonth: Date
    public let weeks: [MonthWeekSnapshot]

    public static let empty = MonthGridSnapshot(displayedMonth: DateUtils.startOfMonth(for: Date()), weeks: [])

    public init(displayedMonth: Date, weeks: [MonthWeekSnapshot]) {
        self.displayedMonth = displayedMonth
        self.weeks = weeks
    }

    /// 根据某月和当月每日事项字典，使用整数日期偏移 + 7-bit 位掩码一次性构建整月布局快照
    public static func build(for displayedMonth: Date, monthItemsByDate: [Date: [UnifiedItem]]) -> MonthGridSnapshot {
        let gridDays = DateUtils.daysInMonthGrid(for: displayedMonth)
        return build(fromGridDays: gridDays, focusMonth: displayedMonth, monthItemsByDate: monthItemsByDate)
    }

    /// O(7) 单周快照构建：供无限连续周流按需缓存，滚动时绝不触发整月或跨年全量重算
    public static func buildWeek(
        startingAt weekStart: Date,
        focusMonth: Date,
        monthItemsByDate: [Date: [UnifiedItem]]
    ) -> MonthWeekSnapshot {
        let cal = DateUtils.calendar
        let monday = DateUtils.startOfWeek(for: weekStart)
        var weekDays: [Date] = []
        weekDays.reserveCapacity(7)
        for offset in 0..<7 {
            if let d = cal.date(byAdding: .day, value: offset, to: monday) {
                weekDays.append(d)
            }
        }
        let snapshot = build(fromGridDays: weekDays, focusMonth: focusMonth, monthItemsByDate: monthItemsByDate)
        return snapshot.weeks.first ?? MonthWeekSnapshot(id: 0, weekStartDate: monday, days: [], items: [], columnItemCounts: Array(repeating: 0, count: 7))
    }

    private static func build(
        fromGridDays gridDays: [Date],
        focusMonth: Date,
        monthItemsByDate: [Date: [UnifiedItem]]
    ) -> MonthGridSnapshot {
        let cal = DateUtils.calendar
        guard let firstDay = gridDays.first, gridDays.count >= 7, gridDays.count % 7 == 0 else {
            return MonthGridSnapshot(displayedMonth: focusMonth, weeks: [])
        }

        let weekCount = gridDays.count / 7
        let firstDayStart = cal.startOfDay(for: firstDay)
        let focusYM = DateUtils.yearMonthInt(for: focusMonth)
        let todayStart = cal.startOfDay(for: Date())

        // 1. 一次性构建所有格子的日期元数据（公历文案、农历文案、归属年月、周末、是否今日）
        var dayMetas: [MonthDayCellMeta] = []
        dayMetas.reserveCapacity(gridDays.count)
        var dayKeyToIndex: [Date: Int] = Dictionary(minimumCapacity: gridDays.count)

        for (idx, date) in gridDays.enumerated() {
            let dayKey = cal.startOfDay(for: date)
            dayKeyToIndex[dayKey] = idx
            let comps = cal.dateComponents([.year, .month, .day], from: date)
            let ym = (comps.year ?? 0) * 100 + (comps.month ?? 0)
            let dayNum = comps.day ?? 1
            let dayNumStr = dayNum == 1 ? "\(comps.month ?? 1)月1日" : "\(dayNum)日"
            let isCurrentMonth = (ym == focusYM)
            let isToday = (dayKey == todayStart)
            let colIdx = idx % 7

            dayMetas.append(MonthDayCellMeta(
                date: date,
                dayKey: dayKey,
                yearMonthInt: ym,
                dayNumberString: dayNumStr,
                lunarString: DateUtils.lunarDayString(for: date),
                isCurrentMonth: isCurrentMonth,
                isToday: isToday,
                isFirstDayOfMonth: dayNum == 1,
                isWeekend: colIdx >= 5
            ))
        }

        // 2. 收集整月唯一事项并 O(1) 映射到各自覆盖的周行候选列表
        struct Candidate {
            let item: UnifiedItem
            let startCol: Int
            let span: Int
            let isSpanningBanner: Bool
            let isContinuesFromPrev: Bool
            let isContinuesToNext: Bool
        }

        var seenIDs = Set<String>()
        var weekCandidates: [[Candidate]] = Array(repeating: [], count: weekCount)

        for meta in dayMetas {
            guard let items = monthItemsByDate[meta.dayKey], !items.isEmpty else { continue }
            for item in items {
                guard seenIDs.insert(item.id).inserted else { continue }

                if item.type == .event {
                    let sDay = cal.startOfDay(for: item.startDate ?? meta.dayKey)
                    var eDay = cal.startOfDay(for: item.endDate ?? sDay)
                    if item.isAllDay && item.endDate == eDay && eDay > sDay {
                        eDay = cal.date(byAdding: .day, value: -1, to: eDay) ?? sDay
                    }

                    let rawStartIdx = dayKeyToIndex[sDay] ?? (cal.dateComponents([.day], from: firstDayStart, to: sDay).day ?? 0)
                    let rawEndIdx = dayKeyToIndex[eDay] ?? (cal.dateComponents([.day], from: firstDayStart, to: eDay).day ?? rawStartIdx)

                    let clampedStart = max(0, rawStartIdx)
                    let clampedEnd = min(gridDays.count - 1, max(rawStartIdx, rawEndIdx))
                    guard clampedStart <= clampedEnd else { continue }

                    let isBanner = (rawEndIdx > rawStartIdx) || item.isAllDay
                    var cur = clampedStart
                    while cur <= clampedEnd {
                        let wIdx = cur / 7
                        let weekLastIdx = (wIdx + 1) * 7 - 1
                        let segEnd = min(clampedEnd, weekLastIdx)
                        let startCol = cur % 7
                        let span = segEnd - cur + 1
                        let isPrev = (cur == wIdx * 7) && (rawStartIdx < wIdx * 7)
                        let isNext = (segEnd == weekLastIdx) && (rawEndIdx > weekLastIdx)

                        weekCandidates[wIdx].append(Candidate(
                            item: item,
                            startCol: startCol,
                            span: span,
                            isSpanningBanner: isBanner,
                            isContinuesFromPrev: isPrev,
                            isContinuesToNext: isNext
                        ))
                        cur = segEnd + 1
                    }
                } else {
                    let dueDay = cal.startOfDay(for: item.startDate ?? meta.dayKey)
                    guard let idx = dayKeyToIndex[dueDay] else { continue }
                    let wIdx = idx / 7
                    let col = idx % 7
                    weekCandidates[wIdx].append(Candidate(
                        item: item,
                        startCol: col,
                        span: 1,
                        isSpanningBanner: false,
                        isContinuesFromPrev: false,
                        isContinuesToNext: false
                    ))
                }
            }
        }

        // 3. 按周排序 + 7-bit 位掩码零碰撞轨道分配
        var weeks: [MonthWeekSnapshot] = []
        weeks.reserveCapacity(weekCount)

        for wIdx in 0..<weekCount {
            var candidates = weekCandidates[wIdx]
            candidates.sort { c1, c2 in
                if c1.isSpanningBanner != c2.isSpanningBanner {
                    return c1.isSpanningBanner && !c2.isSpanningBanner
                }
                if c1.span != c2.span {
                    return c1.span > c2.span
                }
                if c1.startCol != c2.startCol {
                    return c1.startCol < c2.startCol
                }
                return c1.item.title < c2.item.title
            }

            var trackMasks: [UInt8] = []
            var layoutItems: [MonthWeekLayoutItem] = []
            layoutItems.reserveCapacity(candidates.count)
            var colCounts = Array(repeating: 0, count: 7)

            for c in candidates {
                let mask: UInt8 = UInt8(((1 << c.span) - 1) << c.startCol)
                var assignedTrack = -1
                for t in 0..<trackMasks.count {
                    if (trackMasks[t] & mask) == 0 {
                        assignedTrack = t
                        trackMasks[t] |= mask
                        break
                    }
                }
                if assignedTrack == -1 {
                    assignedTrack = trackMasks.count
                    trackMasks.append(mask)
                }

                for col in c.startCol..<(c.startCol + c.span) {
                    colCounts[col] += 1
                }

                let iconName: String?
                if c.isSpanningBanner {
                    let t = c.item.title
                    if t.contains("节") || t.contains("霜降") || t.contains("立冬") || t.contains("寒露") {
                        iconName = "star.fill"
                    } else if t.contains("生日") {
                        iconName = "gift.fill"
                    } else {
                        iconName = nil
                    }
                } else {
                    iconName = nil
                }

                layoutItems.append(MonthWeekLayoutItem(
                    item: c.item,
                    startCol: c.startCol,
                    span: c.span,
                    trackIndex: assignedTrack,
                    isSpanningBanner: c.isSpanningBanner,
                    isContinuesFromPrevWeek: c.isContinuesFromPrev,
                    isContinuesToNextWeek: c.isContinuesToNext,
                    bannerIconName: iconName
                ))
            }

            let sliceStart = wIdx * 7
            let weekDays = Array(dayMetas[sliceStart..<(sliceStart + 7)])
            weeks.append(MonthWeekSnapshot(
                id: wIdx,
                weekStartDate: weekDays.first?.dayKey ?? firstDayStart,
                days: weekDays,
                items: layoutItems,
                columnItemCounts: colCounts
            ))
        }

        return MonthGridSnapshot(displayedMonth: focusMonth, weeks: weeks)
    }
}

/// 待办池清单分组快照（投影阶段 O(B) 一次性构建）
public struct BacklogListGroup: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let color: Color
    public let items: [UnifiedItem]

    public init(id: String, title: String, color: Color, items: [UnifiedItem]) {
        self.id = id
        self.title = title
        self.color = color
        self.items = items
    }
}
