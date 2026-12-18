import Foundation

/// UserDefaults keys in the App Group that the app writes and widgets read. The only place these
/// strings are spelled — app and widget code use the constants.
public enum SharedSettingsKey {
    public static let sundayColorChoice = "sundayColorChoice"
    public static let ddayColorChoice = "ddayColorChoice"
    public static let showTodayTriangle = "showTodayTriangleKey"
    public static let showDDayRing = "showDDayRingKey"
    public static let showMonthIndicators = "showMonthIndicatorsKey"
    public static let showWeekendSeparators = "showWeekendSeparatorsKey"
    public static let showFirstDayLabels = "showFirstDayLabelsKey"
    public static let showSaturdaySeparator = "showSaturdaySeparatorKey"
    public static let showSundaySeparator = "showSundaySeparatorKey"
    public static let weekendSeparatorStyle = "weekendSeparatorStyleKey"
    public static let weekendSeparatorColor = "weekendSeparatorColorKey"
    public static let compactGroupEnabled = "compactGroupEnabledKey"
    public static let compactGroupCharLimit = "compactGroupCharLimitKey"
    public static let compactGroupTimeGap = "compactGroupTimeGapKey"
    /// `true` = weeks start on Monday, `false` or unset = Sunday — the one source of the week
    /// start (`.prd/01-spec.md` §2-1).
    public static let weekStartsMonday = "weekStartsMonday"

    /// Every user setting above — what "reset settings" clears.
    public static let all = [
        sundayColorChoice, ddayColorChoice, showTodayTriangle, showDDayRing, showMonthIndicators,
        showWeekendSeparators, showFirstDayLabels, showSaturdaySeparator, showSundaySeparator,
        weekendSeparatorStyle, weekendSeparatorColor, compactGroupEnabled, compactGroupCharLimit,
        compactGroupTimeGap, weekStartsMonday,
    ]
}

/// App Group data keys shared by the app and widgets.
public enum SharedDataKey {
    public static let dayNotes = "dayNotes"
    public static let ddays = "ddays"
    public static let holidays = "holidays"
    /// `[TalkAlarm]` JSON (`TalkAlarmStore`).
    public static let talkAlarms = "talkAlarms"
}

/// The settings with their one set of defaults — the settings screen shows these and widgets draw with them.
public enum SharedSettings {
    static var store: UserDefaults? { .appGroup }

    private static func bool(_ key: String, _ fallback: Bool) -> Bool {
        guard let store, store.object(forKey: key) != nil else { return fallback }
        return store.bool(forKey: key)
    }

    private static func int(_ key: String, _ fallback: Int) -> Int {
        guard let value = store?.integer(forKey: key), value > 0 else { return fallback }
        return value
    }

    private static func string(_ key: String, _ fallback: String) -> String {
        store?.string(forKey: key) ?? fallback
    }

    public static var sundayColorChoice: String { string(SharedSettingsKey.sundayColorChoice, "none") }
    public static var showTodayTriangle: Bool { bool(SharedSettingsKey.showTodayTriangle, true) }
    public static var showDDayRing: Bool { bool(SharedSettingsKey.showDDayRing, true) }
    public static var showMonthIndicators: Bool { bool(SharedSettingsKey.showMonthIndicators, false) }
    public static var showWeekendSeparators: Bool { bool(SharedSettingsKey.showWeekendSeparators, false) }
    public static var showFirstDayLabels: Bool { bool(SharedSettingsKey.showFirstDayLabels, false) }
    public static var showSaturdaySeparator: Bool { bool(SharedSettingsKey.showSaturdaySeparator, true) }
    public static var showSundaySeparator: Bool { bool(SharedSettingsKey.showSundaySeparator, true) }
    public static var weekendSeparatorStyle: String { string(SharedSettingsKey.weekendSeparatorStyle, "solid") }
    public static var weekendSeparatorColor: String { string(SharedSettingsKey.weekendSeparatorColor, "gray") }
    public static var compactGroupEnabled: Bool { bool(SharedSettingsKey.compactGroupEnabled, true) }
    public static var compactGroupCharLimit: Int { int(SharedSettingsKey.compactGroupCharLimit, 280) }
    public static var compactGroupTimeGap: Int { int(SharedSettingsKey.compactGroupTimeGap, 30) }
    public static var weekStartsMonday: Bool { bool(SharedSettingsKey.weekStartsMonday, false) }
}
