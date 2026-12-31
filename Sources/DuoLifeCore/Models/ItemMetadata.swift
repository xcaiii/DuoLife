import Foundation
@preconcurrency import EventKit
import CoreLocation

// MARK: - 重复规则数据模型

public enum RecurrenceFrequency: String, CaseIterable, Sendable, Codable, Identifiable {
    case daily
    case weekly
    case monthly
    case yearly

    public var id: String { rawValue }

    public var unitTitle: String {
        switch self {
        case .daily: return "天"
        case .weekly: return "周"
        case .monthly: return "月"
        case .yearly: return "年"
        }
    }

    public var everyTitle: String {
        switch self {
        case .daily: return "每天"
        case .weekly: return "每周"
        case .monthly: return "每月"
        case .yearly: return "每年"
        }
    }

    public var ekFrequency: EKRecurrenceFrequency {
        switch self {
        case .daily: return .daily
        case .weekly: return .weekly
        case .monthly: return .monthly
        case .yearly: return .yearly
        }
    }

    public init(ekFrequency: EKRecurrenceFrequency) {
        switch ekFrequency {
        case .daily: self = .daily
        case .weekly: self = .weekly
        case .monthly: self = .monthly
        case .yearly: self = .yearly
        @unknown default: self = .daily
        }
    }
}

/// 星期枚举（rawValue 与 Calendar / EKWeekday 一致：周日=1，周一=2 ... 周六=7）
public enum RecurrenceWeekday: Int, CaseIterable, Sendable, Codable, Identifiable {
    case monday = 2
    case tuesday = 3
    case wednesday = 4
    case thursday = 5
    case friday = 6
    case saturday = 7
    case sunday = 1

    public var id: Int { rawValue }

    public var sortOrder: Int {
        switch self {
        case .monday: return 1
        case .tuesday: return 2
        case .wednesday: return 3
        case .thursday: return 4
        case .friday: return 5
        case .saturday: return 6
        case .sunday: return 7
        }
    }

    public var shortTitle: String {
        switch self {
        case .monday: return "一"
        case .tuesday: return "二"
        case .wednesday: return "三"
        case .thursday: return "四"
        case .friday: return "五"
        case .saturday: return "六"
        case .sunday: return "日"
        }
    }

    public var ekWeekday: EKWeekday {
        switch self {
        case .sunday: return .sunday
        case .monday: return .monday
        case .tuesday: return .tuesday
        case .wednesday: return .wednesday
        case .thursday: return .thursday
        case .friday: return .friday
        case .saturday: return .saturday
        }
    }

    public init?(ekWeekday: EKWeekday) {
        switch ekWeekday {
        case .sunday: self = .sunday
        case .monday: self = .monday
        case .tuesday: self = .tuesday
        case .wednesday: self = .wednesday
        case .thursday: self = .thursday
        case .friday: self = .friday
        case .saturday: self = .saturday
        @unknown default: return nil
        }
    }

    public static let weekdaysSet: Set<RecurrenceWeekday> = [
        .monday, .tuesday, .wednesday, .thursday, .friday
    ]
}

public enum RecurrenceEndCondition: Equatable, Hashable, Sendable {
    case never
    case untilDate(Date)
    case occurrenceCount(Int)
}

public enum RecurrencePreset: String, CaseIterable, Sendable, Identifiable {
    case none
    case daily
    case weekdays
    case weekly
    case biweekly
    case monthly
    case yearly
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: return "不重复"
        case .daily: return "每天"
        case .weekdays: return "每个工作日"
        case .weekly: return "每周"
        case .biweekly: return "每两周"
        case .monthly: return "每月"
        case .yearly: return "每年"
        case .custom: return "自定义..."
        }
    }
}

public struct RecurrenceConfig: Equatable, Hashable, Sendable {
    public var frequency: RecurrenceFrequency
    public var interval: Int
    /// 仅当 frequency == .weekly 时生效；为空表示按开始日期所在星期重复
    public var weekdays: Set<RecurrenceWeekday>
    public var endCondition: RecurrenceEndCondition
    /// 标识来自系统日历/提醒事项的高级复杂规则（如“每月最后一个工作日”），未修改时原样保留避免破坏
    public var isComplexExternalRule: Bool

    public init(
        frequency: RecurrenceFrequency,
        interval: Int = 1,
        weekdays: Set<RecurrenceWeekday> = [],
        endCondition: RecurrenceEndCondition = .never,
        isComplexExternalRule: Bool = false
    ) {
        self.frequency = frequency
        self.interval = max(1, interval)
        self.weekdays = frequency == .weekly ? weekdays : []
        self.endCondition = endCondition
        self.isComplexExternalRule = isComplexExternalRule
    }

    public static func fromPreset(_ preset: RecurrencePreset, endCondition: RecurrenceEndCondition = .never) -> RecurrenceConfig? {
        switch preset {
        case .none:
            return nil
        case .daily:
            return RecurrenceConfig(frequency: .daily, interval: 1, endCondition: endCondition)
        case .weekdays:
            return RecurrenceConfig(frequency: .weekly, interval: 1, weekdays: RecurrenceWeekday.weekdaysSet, endCondition: endCondition)
        case .weekly:
            return RecurrenceConfig(frequency: .weekly, interval: 1, endCondition: endCondition)
        case .biweekly:
            return RecurrenceConfig(frequency: .weekly, interval: 2, endCondition: endCondition)
        case .monthly:
            return RecurrenceConfig(frequency: .monthly, interval: 1, endCondition: endCondition)
        case .yearly:
            return RecurrenceConfig(frequency: .yearly, interval: 1, endCondition: endCondition)
        case .custom:
            return RecurrenceConfig(frequency: .daily, interval: 1, endCondition: endCondition)
        }
    }

    public var matchedPreset: RecurrencePreset {
        guard !isComplexExternalRule else { return .custom }
        switch (frequency, interval, weekdays) {
        case (.daily, 1, _):
            return .daily
        case (.weekly, 1, RecurrenceWeekday.weekdaysSet):
            return .weekdays
        case (.weekly, 1, let days) where days.isEmpty:
            return .weekly
        case (.weekly, 2, let days) where days.isEmpty:
            return .biweekly
        case (.monthly, 1, _):
            return .monthly
        case (.yearly, 1, _):
            return .yearly
        default:
            return .custom
        }
    }

    public var summaryText: String {
        if isComplexExternalRule {
            return "自定义重复（系统规则）"
        }

        let base: String
        if frequency == .weekly && interval == 1 && weekdays == RecurrenceWeekday.weekdaysSet {
            base = "每个工作日"
        } else if frequency == .weekly && interval == 2 && weekdays.isEmpty {
            base = "每两周"
        } else if frequency == .weekly && !weekdays.isEmpty {
            let ordered = weekdays.sorted { $0.sortOrder < $1.sortOrder }.map(\.shortTitle).joined(separator: "、")
            base = interval == 1 ? "每周\(ordered)" : "每 \(interval) 周的周\(ordered)"
        } else if interval == 1 {
            base = frequency.everyTitle
        } else {
            base = "每 \(interval) \(frequency.unitTitle)"
        }

        switch endCondition {
        case .never:
            return base
        case .occurrenceCount(let count):
            return "\(base)，共 \(max(1, count)) 次"
        case .untilDate(let date):
            let comps = DateUtils.calendar.dateComponents([.year, .month, .day], from: date)
            let dateStr = "\(comps.year ?? 0)年\(comps.month ?? 0)月\(comps.day ?? 0)日"
            return "\(base)，至 \(dateStr)"
        }
    }

    // MARK: - EventKit 双向映射

    public init(ekRule: EKRecurrenceRule) {
        let freq = RecurrenceFrequency(ekFrequency: ekRule.frequency)
        let safeInterval = max(1, ekRule.interval)

        var parsedWeekdays: Set<RecurrenceWeekday> = []
        var isComplex = false

        if let monthDays = ekRule.daysOfTheMonth, !monthDays.isEmpty { isComplex = true }
        if let months = ekRule.monthsOfTheYear, !months.isEmpty { isComplex = true }
        if let weeks = ekRule.weeksOfTheYear, !weeks.isEmpty { isComplex = true }
        if let yearDays = ekRule.daysOfTheYear, !yearDays.isEmpty { isComplex = true }
        if let positions = ekRule.setPositions, !positions.isEmpty { isComplex = true }

        if let ekDays = ekRule.daysOfTheWeek, !ekDays.isEmpty {
            if freq != .weekly {
                isComplex = true
            } else {
                for day in ekDays {
                    if day.weekNumber != 0 {
                        isComplex = true
                    } else if let mapped = RecurrenceWeekday(ekWeekday: day.dayOfTheWeek) {
                        parsedWeekdays.insert(mapped)
                    }
                }
            }
        }

        let end: RecurrenceEndCondition
        if let ekEnd = ekRule.recurrenceEnd {
            if let endDate = ekEnd.endDate {
                end = .untilDate(DateUtils.startOfDay(for: endDate))
            } else if ekEnd.occurrenceCount > 0 {
                end = .occurrenceCount(ekEnd.occurrenceCount)
            } else {
                end = .never
            }
        } else {
            end = .never
        }

        self.frequency = freq
        self.interval = safeInterval
        self.weekdays = isComplex ? [] : parsedWeekdays
        self.endCondition = end
        self.isComplexExternalRule = isComplex
    }

    public func toEKRecurrenceRule() -> EKRecurrenceRule {
        let ekEnd: EKRecurrenceEnd?
        switch endCondition {
        case .never:
            ekEnd = nil
        case .untilDate(let date):
            ekEnd = EKRecurrenceEnd(end: DateUtils.endOfDay(for: date))
        case .occurrenceCount(let count):
            ekEnd = EKRecurrenceEnd(occurrenceCount: max(1, count))
        }

        let safeInterval = max(1, interval)
        if frequency == .weekly && !weekdays.isEmpty {
            let ekDays = weekdays
                .sorted { $0.sortOrder < $1.sortOrder }
                .map { EKRecurrenceDayOfWeek($0.ekWeekday) }
            return EKRecurrenceRule(
                recurrenceWith: .weekly,
                interval: safeInterval,
                daysOfTheWeek: ekDays,
                daysOfTheMonth: nil,
                monthsOfTheYear: nil,
                weeksOfTheYear: nil,
                daysOfTheYear: nil,
                setPositions: nil,
                end: ekEnd
            )
        }

        return EKRecurrenceRule(
            recurrenceWith: frequency.ekFrequency,
            interval: safeInterval,
            end: ekEnd
        )
    }

    /// 将重复规则安全写回 EKCalendarItem（若为未修改的外部复杂规则，保留原有规则不变）
    public static func apply(_ recurrence: RecurrenceConfig?, to item: EKCalendarItem) {
        if let recurrence, recurrence.isComplexExternalRule {
            return
        }
        if let recurrence {
            item.recurrenceRules = [recurrence.toEKRecurrenceRule()]
        } else {
            item.recurrenceRules = nil
        }
    }
}

/// 重复日程修改/删除的生效范围
public enum EventSaveSpan: String, CaseIterable, Sendable, Identifiable {
    case thisEvent
    case futureEvents

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .thisEvent: return "仅此日程"
        case .futureEvents: return "此及将来"
        }
    }

    public var ekSpan: EKSpan {
        switch self {
        case .thisEvent: return .thisEvent
        case .futureEvents: return .futureEvents
        }
    }
}

// MARK: - 位置 / 地理位置数据模型

public enum LocationProximity: String, CaseIterable, Sendable, Codable, Identifiable {
    case none
    case enter
    case leave

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: return "仅地点"
        case .enter: return "到达时"
        case .leave: return "离开时"
        }
    }

    public var ekProximity: EKAlarmProximity {
        switch self {
        case .none: return .none
        case .enter: return .enter
        case .leave: return .leave
        }
    }

    public init(ekProximity: EKAlarmProximity) {
        switch ekProximity {
        case .none: self = .none
        case .enter: self = .enter
        case .leave: self = .leave
        @unknown default: self = .none
        }
    }
}

public struct ItemLocation: Equatable, Hashable, Sendable {
    public static let defaultGeofenceRadius: Double = 100.0

    public var title: String
    public var latitude: Double?
    public var longitude: Double?
    /// 地理围栏半径（米）；0 表示使用系统默认值
    public var radius: Double
    /// 仅对提醒事项地理围栏生效；日历日程恒为 .none
    public var proximity: LocationProximity

    public init(
        title: String,
        latitude: Double? = nil,
        longitude: Double? = nil,
        radius: Double = 0,
        proximity: LocationProximity = .none
    ) {
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.latitude = latitude
        self.longitude = longitude
        self.radius = max(0, radius)
        self.proximity = proximity
    }

    public var hasCoordinates: Bool {
        latitude != nil && longitude != nil
    }

    public var displayText: String {
        switch proximity {
        case .enter: return "到达 \(title)"
        case .leave: return "离开 \(title)"
        case .none: return title
        }
    }

    public var radiusDisplayText: String {
        let meters = radius > 0 ? radius : Self.defaultGeofenceRadius
        if meters >= 1000 {
            let km = meters / 1000.0
            return km.rounded() == km ? "\(Int(km)) 公里" : String(format: "%.1f 公里", km)
        }
        return "\(Int(meters)) 米"
    }

    // MARK: - EventKit 双向映射

    public func toEKStructuredLocation(defaultRadiusIfGeofence: Bool = false) -> EKStructuredLocation {
        let structured = EKStructuredLocation(title: title)
        if let lat = latitude, let lon = longitude {
            structured.geoLocation = CLLocation(latitude: lat, longitude: lon)
        }
        if radius > 0 {
            structured.radius = radius
        } else if defaultRadiusIfGeofence {
            structured.radius = Self.defaultGeofenceRadius
        }
        return structured
    }

    public static func from(event: EKEvent) -> ItemLocation? {
        if let structured = event.structuredLocation {
            let rawTitle = (structured.title ?? event.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !rawTitle.isEmpty || structured.geoLocation != nil {
                let coord = structured.geoLocation?.coordinate
                let resolvedTitle = rawTitle.isEmpty ? "已定位地点" : rawTitle
                return ItemLocation(
                    title: resolvedTitle,
                    latitude: coord?.latitude,
                    longitude: coord?.longitude,
                    radius: structured.radius,
                    proximity: .none
                )
            }
        }
        if let plain = event.location?.trimmingCharacters(in: .whitespacesAndNewlines), !plain.isEmpty {
            return ItemLocation(title: plain)
        }
        return nil
    }

    public static func from(reminder: EKReminder) -> ItemLocation? {
        if let alarms = reminder.alarms,
           let geoAlarm = alarms.first(where: { $0.structuredLocation != nil || $0.proximity != .none }),
           let structured = geoAlarm.structuredLocation {
            let rawTitle = (structured.title ?? reminder.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let coord = structured.geoLocation?.coordinate
            if !rawTitle.isEmpty || coord != nil {
                return ItemLocation(
                    title: rawTitle.isEmpty ? "已定位地点" : rawTitle,
                    latitude: coord?.latitude,
                    longitude: coord?.longitude,
                    radius: structured.radius,
                    proximity: LocationProximity(ekProximity: geoAlarm.proximity)
                )
            }
        }
        if let plain = reminder.location?.trimmingCharacters(in: .whitespacesAndNewlines), !plain.isEmpty {
            return ItemLocation(title: plain, proximity: .none)
        }
        return nil
    }

    public static func apply(_ location: ItemLocation?, to event: EKEvent) {
        guard let location, !location.title.isEmpty else {
            event.structuredLocation = nil
            event.location = nil
            return
        }
        var normalized = location
        normalized.proximity = .none
        event.structuredLocation = normalized.toEKStructuredLocation(defaultRadiusIfGeofence: false)
    }

    /// 将位置/地理围栏写回 EKReminder，同时完整保留既有的按时间提醒（EKAlarm）
    public static func apply(_ location: ItemLocation?, to reminder: EKReminder) {
        let nonLocationAlarms = (reminder.alarms ?? []).filter { alarm in
            alarm.structuredLocation == nil && alarm.proximity == .none
        }

        guard let location, !location.title.isEmpty else {
            reminder.alarms = nonLocationAlarms.isEmpty ? nil : nonLocationAlarms
            reminder.location = nil
            return
        }

        if location.hasCoordinates {
            let effectiveProximity: LocationProximity = (location.proximity == .none) ? .enter : location.proximity
            let geoAlarm = EKAlarm()
            geoAlarm.structuredLocation = location.toEKStructuredLocation(defaultRadiusIfGeofence: true)
            geoAlarm.proximity = effectiveProximity.ekProximity
            reminder.alarms = nonLocationAlarms + [geoAlarm]
            reminder.location = location.title
        } else {
            // 无坐标时保留纯文本地点，避免写入无效空坐标围栏闹钟
            reminder.alarms = nonLocationAlarms.isEmpty ? nil : nonLocationAlarms
            reminder.location = location.title
        }
    }
}
