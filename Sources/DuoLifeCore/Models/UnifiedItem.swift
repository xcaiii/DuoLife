import Foundation
import SwiftUI

public enum ItemType: String, Sendable, Codable {
    case event
    case reminder
}

public struct UnifiedItem: Identifiable, Equatable, Sendable {
    public let id: String
    /// 针对 EKEvent 的精确事件实例标识（支持重复日程实例定位）
    public let eventIdentifier: String?
    public var title: String {
        didSet {
            if title != oldValue {
                displayTitle = Self.computeDisplayTitle(from: title)
            }
        }
    }
    public var type: ItemType
    public var startDate: Date? {
        didSet { recomputeTimeTexts() }
    }
    public var endDate: Date? {
        didSet { recomputeTimeTexts() }
    }
    public var isAllDay: Bool {
        didSet { recomputeTimeTexts() }
    }
    public var isCompleted: Bool
    public var priority: Int // 0: None, 1-4: High, 5: Medium, 6-9: Low
    public var listID: String
    public var listName: String
    public var listColor: Color
    public var isLightColor: Bool
    public var isRecurring: Bool
    public var recurrence: RecurrenceConfig?
    public var location: ItemLocation?
    public var notes: String? {
        didSet {
            cleanNotes = Self.computeCleanNotes(from: notes)
        }
    }

    // MARK: - 构造期预计算字段（消除 SwiftUI 渲染热路径重复字符串分割与日期格式化）
    public private(set) var displayTitle: String
    public private(set) var cleanNotes: String?
    public private(set) var timeText: String?
    public private(set) var timeRangeText: String

    public init(
        id: String,
        eventIdentifier: String? = nil,
        title: String,
        type: ItemType,
        startDate: Date? = nil,
        endDate: Date? = nil,
        isAllDay: Bool = false,
        isCompleted: Bool = false,
        priority: Int = 0,
        listID: String = "",
        listName: String = "",
        listColor: Color = .blue,
        isLightColor: Bool = false,
        isRecurring: Bool = false,
        recurrence: RecurrenceConfig? = nil,
        location: ItemLocation? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.eventIdentifier = eventIdentifier
        self.title = title
        self.type = type
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.isCompleted = isCompleted
        self.priority = priority
        self.listID = listID
        self.listName = listName
        self.listColor = listColor
        self.isLightColor = isLightColor
        self.isRecurring = isRecurring || recurrence != nil
        self.recurrence = recurrence
        self.location = location
        self.notes = notes
        self.displayTitle = Self.computeDisplayTitle(from: title)
        self.cleanNotes = Self.computeCleanNotes(from: notes)
        self.timeText = (!isAllDay && startDate != nil) ? DateUtils.formatTime(startDate!) : nil
        self.timeRangeText = type == .event
            ? DateUtils.formatTimeRange(start: startDate, end: endDate, isAllDay: isAllDay)
            : (isAllDay ? "全天" : (startDate.map { DateUtils.formatTime($0) } ?? ""))
    }

    public var isUndated: Bool {
        type == .reminder && startDate == nil && endDate == nil
    }

    private mutating func recomputeTimeTexts() {
        self.timeText = (!isAllDay && startDate != nil) ? DateUtils.formatTime(startDate!) : nil
        self.timeRangeText = type == .event
            ? DateUtils.formatTimeRange(start: startDate, end: endDate, isAllDay: isAllDay)
            : (isAllDay ? "全天" : (startDate.map { DateUtils.formatTime($0) } ?? ""))
    }

    private static func computeDisplayTitle(from title: String) -> String {
        guard title.contains("#") else { return title }
        let words = title.split(separator: " ", omittingEmptySubsequences: false)
        let filtered = words.filter { !$0.hasPrefix("#") }
        let result = filtered.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return result.isEmpty ? title : result
    }

    private static func computeCleanNotes(from notes: String?) -> String? {
        guard let trimmed = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    public static func == (lhs: UnifiedItem, rhs: UnifiedItem) -> Bool {
        lhs.id == rhs.id &&
        lhs.eventIdentifier == rhs.eventIdentifier &&
        lhs.isCompleted == rhs.isCompleted &&
        lhs.title == rhs.title &&
        lhs.startDate == rhs.startDate &&
        lhs.endDate == rhs.endDate &&
        lhs.isAllDay == rhs.isAllDay &&
        lhs.priority == rhs.priority &&
        lhs.listID == rhs.listID &&
        lhs.listName == rhs.listName &&
        lhs.isLightColor == rhs.isLightColor &&
        lhs.isRecurring == rhs.isRecurring &&
        lhs.recurrence == rhs.recurrence &&
        lhs.location == rhs.location &&
        lhs.notes == rhs.notes
    }
}
