import Foundation

public final class FilterPreferences: Sendable {
    private static let currentModeKey = "DuoLife.CurrentAppMode"
    private static let legacyKey = "DuoLife.ExcludedCalendarIDs"

    private static func modeKey(for mode: AppMode) -> String {
        switch mode {
        case .work:
            return "DuoLife.WorkExcludedCalendarIDs"
        case .life:
            return "DuoLife.LifeExcludedCalendarIDs"
        }
    }

    // MARK: - 当前模式存取

    public static func loadCurrentMode() -> AppMode {
        guard let raw = UserDefaults.standard.string(forKey: currentModeKey),
              let mode = AppMode(rawValue: raw) else {
            return .work
        }
        return mode
    }

    public static func saveCurrentMode(_ mode: AppMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: currentModeKey)
    }

    // MARK: - 模式独立排除列表存取

    public static func loadExcludedIDs(for mode: AppMode) -> Set<String> {
        let key = modeKey(for: mode)
        if let array = UserDefaults.standard.stringArray(forKey: key) {
            return Set(array)
        }
        // 向后兼容迁移：若工作模式从未单独保存过，但存在历史全局设置，则继承旧设置
        if mode == .work, let legacy = UserDefaults.standard.stringArray(forKey: legacyKey) {
            return Set(legacy)
        }
        return []
    }

    public static func saveExcludedIDs(_ ids: Set<String>, for mode: AppMode) {
        let key = modeKey(for: mode)
        UserDefaults.standard.set(Array(ids), forKey: key)
    }
    // MARK: - 模式独立默认新建目标 (Default List / Calendar for New Items)

    private static func defaultReminderListKey(for mode: AppMode) -> String {
        "DuoLife.\(mode.rawValue).DefaultReminderListID"
    }

    private static func defaultCalendarKey(for mode: AppMode) -> String {
        "DuoLife.\(mode.rawValue).DefaultCalendarID"
    }

    public static func loadDefaultReminderListID(for mode: AppMode) -> String? {
        UserDefaults.standard.string(forKey: defaultReminderListKey(for: mode))
    }

    public static func saveDefaultReminderListID(_ id: String?, for mode: AppMode) {
        let key = defaultReminderListKey(for: mode)
        if let id = id, !id.isEmpty {
            UserDefaults.standard.set(id, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    public static func loadDefaultCalendarID(for mode: AppMode) -> String? {
        UserDefaults.standard.string(forKey: defaultCalendarKey(for: mode))
    }

    public static func saveDefaultCalendarID(_ id: String?, for mode: AppMode) {
        let key = defaultCalendarKey(for: mode)
        if let id = id, !id.isEmpty {
            UserDefaults.standard.set(id, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    // MARK: - 待办列表自定义排序 (Reminder Lists Custom Ordering)

    private static let reminderListOrderKey = "DuoLife.ReminderListOrder"

    public static func loadReminderListOrder() -> [String] {
        UserDefaults.standard.stringArray(forKey: reminderListOrderKey) ?? []
    }

    public static func saveReminderListOrder(_ order: [String]) {
        UserDefaults.standard.set(order, forKey: reminderListOrderKey)
    }

    // MARK: - 模式独立上次选择的待办列表记忆 (Last Selected List Memory per Mode)

    private static func lastSelectedListKey(for mode: AppMode) -> String {
        "DuoLife.\(mode.rawValue).LastSelectedReminderListID"
    }

    public static func loadLastSelectedListID(for mode: AppMode) -> String? {
        UserDefaults.standard.string(forKey: lastSelectedListKey(for: mode))
    }

    public static func saveLastSelectedListID(_ id: String?, for mode: AppMode) {
        let key = lastSelectedListKey(for: mode)
        if let id = id, !id.isEmpty {
            UserDefaults.standard.set(id, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    // MARK: - 向后兼容方法 (默认操作当前模式)

    public static func loadExcludedIDs() -> Set<String> {
        loadExcludedIDs(for: loadCurrentMode())
    }

    public static func saveExcludedIDs(_ ids: Set<String>) {
        saveExcludedIDs(ids, for: loadCurrentMode())
    }

    public static func resetPreferences() {
        UserDefaults.standard.removeObject(forKey: currentModeKey)
        UserDefaults.standard.removeObject(forKey: legacyKey)
        UserDefaults.standard.removeObject(forKey: modeKey(for: .work))
        UserDefaults.standard.removeObject(forKey: modeKey(for: .life))
        UserDefaults.standard.removeObject(forKey: defaultReminderListKey(for: .work))
        UserDefaults.standard.removeObject(forKey: defaultReminderListKey(for: .life))
        UserDefaults.standard.removeObject(forKey: defaultCalendarKey(for: .work))
        UserDefaults.standard.removeObject(forKey: defaultCalendarKey(for: .life))
    }
}
