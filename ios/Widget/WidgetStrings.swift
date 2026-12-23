//
//  WidgetStrings.swift
//  Widget
//
//  Helper for loading localized strings based on app's selected language
//

import TeumCore
import TeumWidgetSupport
import Foundation

/// Helper for getting localized strings based on the app's selected language
/// This replaces NSLocalizedString in widgets to respect the app's language setting
enum WidgetStrings {
    private static let languageKey = "AppLanguage"

    /// Cache for language bundles to avoid repeated file system access
    private static var bundleCache: [String: Bundle] = [:]
    private static let cacheLock = NSLock()

    /// Get the app's selected language from App Group
    private static var appLanguage: String {
        guard let appGroupDefaults = UserDefaults.appGroup else {
            // Log warning and fall back to system locale (avoid print in release)
            NSLog("[WidgetStrings] App Group UserDefaults unavailable; using system locale")
            return Locale.current.language.languageCode?.identifier ?? "en"
        }

        // Get stored language or fall back to system locale
        if let storedLanguage = appGroupDefaults.string(forKey: languageKey) {
            return storedLanguage
        } else {
            // No language set yet, use system locale
            return Locale.current.language.languageCode?.identifier ?? "en"
        }
    }

    /// Get the bundle for the app's selected language
    private static func getLanguageBundle() -> Bundle {
        let language = appLanguage

        // Check cache first (thread-safe)
        cacheLock.lock()
        if let cachedBundle = bundleCache[language] {
            cacheLock.unlock()
            return cachedBundle
        }
        cacheLock.unlock()

        // Load bundle for the specific language
        let bundle: Bundle = if let path = Bundle.main.path(forResource: language, ofType: "lproj"),
                                let languageBundle = Bundle(path: path)
        {
            languageBundle
        } else {
            // Fallback to main bundle if language bundle not found
            Bundle.main
        }

        // Cache the bundle (thread-safe)
        cacheLock.lock()
        bundleCache[language] = bundle
        cacheLock.unlock()

        return bundle
    }

    /// Clear the bundle cache when language changes
    static func clearCache() {
        cacheLock.lock()
        bundleCache.removeAll()
        cacheLock.unlock()
    }

    /// Get a localized string for the given key
    /// - Parameters:
    ///   - key: The localization key
    ///   - comment: Optional comment for context (not used at runtime)
    /// - Returns: The localized string for the app's selected language
    static func localized(_ key: String, comment _: String = "") -> String {
        let bundle = getLanguageBundle()
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }

    /// Get a localized string with formatting
    /// - Parameters:
    ///   - key: The localization key
    ///   - args: Arguments for string formatting
    /// - Returns: The formatted localized string
    static func localizedFormat(_ key: String, _ args: CVarArg...) -> String {
        let format = localized(key)
        return String(format: format, arguments: args)
    }

    /// Get a localized string with a single integer replacement
    /// Handles the common pattern of replacing %d in localized strings. As in `String(format:)`,
    /// "%%" in the string is one percent sign.
    static func localizedWithNumber(_ key: String, _ number: Int) -> String {
        // A language with a separate singular, such as English, adds it under "<key>.one".
        let singular = localized(key + ".one")
        let localizedString = (number == 1 && singular != key + ".one" ? singular : localized(key))
            .replacingOccurrences(of: "%%", with: "%")
        // Handle both %d and %@ patterns
        if localizedString.contains("%d") {
            return localizedString.replacingOccurrences(of: "%d", with: String(number))
        } else if localizedString.contains("%@") {
            return localizedString.replacingOccurrences(of: "%@", with: String(number))
        }
        return localizedString
    }

    /// Get a localized string for plurals
    /// - Parameters:
    ///   - singularKey: Key for singular form
    ///   - pluralKey: Key for plural form
    ///   - count: The count to determine which form to use
    /// - Returns: The appropriate localized string
    static func localizedPlural(singular singularKey: String, plural pluralKey: String, count: Int) -> String {
        let key = count == 1 ? singularKey : pluralKey
        return localizedWithNumber(key, count)
    }
}
