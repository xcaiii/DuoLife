import Foundation

public struct ParsedNaturalLanguageItem: Equatable, Sendable {
    public let originalText: String
    public let cleanTitle: String
    public let parsedDate: Date?
    public let hasSpecificTime: Bool
    public let detectedDateString: String?
    public let priority: Int // 0: None, 1: High, 5: Medium, 9: Low
    public let isEventSuggested: Bool

    public var hasDate: Bool {
        parsedDate != nil
    }

    public var displayBadgeText: String? {
        guard let detected = detectedDateString else {
            if priority > 0 {
                return priority == 1 ? "高优(!!!)" : (priority == 5 ? "中优(!!)" : "低优(!)")
            }
            return nil
        }
        var info = detected
        if priority > 0 {
            let pStr = priority == 1 ? "高优(!!!)" : (priority == 5 ? "中优(!!)" : "低优(!)")
            info += " · \(pStr)"
        }
        return info
    }
}

public final class NaturalLanguageParser: Sendable {
    public static let shared = NaturalLanguageParser()

    private let detector: NSDataDetector? = {
        try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
    }()

    /// 快速预检字符集：无数字、中文时间词或日期符号时直接短路跳过昂贵的 NSDataDetector
    private static let dateTriggerScalars = CharacterSet.decimalDigits.union(
        CharacterSet(charactersIn: ":：/-今明后昨前本周下上星期礼拜天日号月年点分刻半早中晚午夜凌")
    )
    private static let englishDateHints = [
        "today", "tomorrow", "yesterday", "tonight", "next", "this", "noon", "midnight",
        "mon", "tue", "wed", "thu", "fri", "sat", "sun",
        "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec",
        "am", "pm"
    ]
    private static let eventKeywords = ["开会", "会议", "日程", "面谈", "聚餐", "通话", "call", "meeting"]
    private static let timeIndicators = ["点", "分", ":", "am", "pm", "下午", "上午", "晚上", "中午", "早", "晚", "half", "noon", "midnight"]

    public init() {}

    @inline(__always)
    private static func mightContainDate(_ text: String) -> Bool {
        var hasASCIILetter = false
        for scalar in text.unicodeScalars {
            if dateTriggerScalars.contains(scalar) {
                return true
            }
            let v = scalar.value
            if (v >= 65 && v <= 90) || (v >= 97 && v <= 122) {
                hasASCIILetter = true
            }
        }
        if hasASCIILetter {
            let lower = text.lowercased()
            return englishDateHints.contains { lower.contains($0) }
        }
        return false
    }

    public func parse(_ text: String) -> ParsedNaturalLanguageItem {
        var working = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !working.isEmpty else {
            return ParsedNaturalLanguageItem(
                originalText: text,
                cleanTitle: "",
                parsedDate: nil,
                hasSpecificTime: false,
                detectedDateString: nil,
                priority: 0,
                isEventSuggested: false
            )
        }

        // 1. 优先级提取 (!, !!, !!!)
        var priority = 0
        if working.contains("!!!") {
            priority = 1
            working = working.replacingOccurrences(of: "!!!", with: " ")
        } else if working.contains("!!") {
            priority = 5
            working = working.replacingOccurrences(of: "!!", with: " ")
        } else if working.contains("!") {
            priority = 9
            working = working.replacingOccurrences(of: "!", with: " ")
        }

        // 2. 意图探测 (开会/会议/通话等偏向日程)
        let isEventSuggested = Self.eventKeywords.contains { working.localizedCaseInsensitiveContains($0) }

        // 3. 预检命中后才调用 macOS 原生 NSDataDetector 提取时间与日期
        var parsedDate: Date? = nil
        var detectedDateString: String? = nil
        var hasSpecificTime = false

        if Self.mightContainDate(working), let detector = detector {
            let nsWorking = working as NSString
            let matches = detector.matches(in: working, options: [], range: NSRange(location: 0, length: nsWorking.length))
            if let firstMatch = matches.first, let date = firstMatch.date {
                let matchedStr = nsWorking.substring(with: firstMatch.range)
                detectedDateString = matchedStr
                parsedDate = date
                hasSpecificTime = Self.timeIndicators.contains { matchedStr.localizedCaseInsensitiveContains($0) }

                // 剔除时间短语，保留纯净任务标题
                let remaining = nsWorking.replacingCharacters(in: firstMatch.range, with: " ")
                let trimmed = remaining.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    working = trimmed
                }
            }
        }

        let cleanTitle = working.trimmingCharacters(in: .whitespacesAndNewlines)
        return ParsedNaturalLanguageItem(
            originalText: text,
            cleanTitle: cleanTitle.isEmpty ? text : cleanTitle,
            parsedDate: parsedDate,
            hasSpecificTime: hasSpecificTime,
            detectedDateString: detectedDateString,
            priority: priority,
            isEventSuggested: isEventSuggested
        )
    }
}
