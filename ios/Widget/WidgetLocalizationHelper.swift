//
//  WidgetLocalizationHelper.swift
//  Widget
//
//  Shared helper for consistent localization in widgets
//

import TeumCore
import TeumWidgetSupport
import Foundation

/// Helper class to provide consistent localization across all widgets
enum WidgetLocalizationHelper {
    private static let languageKey = "AppLanguage"

    /// Get the app's selected locale (not system locale)
    static var appLocale: Locale {
        guard let appGroupDefaults = UserDefaults.appGroup else {
            // Log warning and fall back to system locale
            NSLog("[WidgetLocalizationHelper] App Group UserDefaults unavailable; using system locale")
            return Locale.current
        }

        // Get stored language or fall back to system locale
        let appLanguage = appGroupDefaults.string(forKey: languageKey) ?? Locale.current.language.languageCode?.identifier ?? "en"
        return Locale(identifier: appLanguage)
    }

    /// Get the app's selected language code
    static var appLanguage: String {
        guard let appGroupDefaults = UserDefaults.appGroup else {
            // Log warning and fall back to system locale
            NSLog("[WidgetLocalizationHelper] App Group UserDefaults unavailable; using system locale")
            return Locale.current.language.languageCode?.identifier ?? "en"
        }

        // Get stored language or fall back to system locale
        return appGroupDefaults.string(forKey: languageKey) ?? Locale.current.language.languageCode?.identifier ?? "en"
    }

    /// Create a DateFormatter with app's locale
    static func createDateFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = appLocale
        return formatter
    }

    /// Get localized weekday symbols
    static var shortWeekdaySymbols: [String] {
        var calendar = Calendar.current
        calendar.locale = appLocale
        return calendar.shortWeekdaySymbols
    }

    /// Get localized weekday symbols
    static var weekdaySymbols: [String] {
        var calendar = Calendar.current
        calendar.locale = appLocale
        return calendar.weekdaySymbols
    }

    /// Create a calendar with app's locale
    static var appCalendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = appLocale
        return calendar
    }
}
