//
//  LanguageService.swift
//  Application
//
//  Language service without UI dependencies (Clean Architecture)
//

import TeumCore
import Foundation

/// Language service for managing app localization
/// This is a pure service without UI dependencies
public final class LanguageService {
    public private(set) var locale: Locale = .current
    public private(set) var currentLanguage: String = "en"
    public private(set) var bundle = Bundle.main

    // Supported languages
    public static let supportedLanguages = ["en", "ko"]

    // UserDefaults 키
    private let languageKey = "AppLanguage" // "ko" or "en"

    // Bundle cache to prevent memory issues
    private var bundleCache = NSCache<NSString, Bundle>()

    // Notification for language change
    public static let languageDidChangeNotification = Notification.Name("LanguageDidChange")

    // Singleton instance
    public static let shared = LanguageService()

    #if DEBUG
        // Test-only method to reset the service state
        func resetForTesting() {
            // Clear UserDefaults completely
            UserDefaults.standard.removeObject(forKey: languageKey)
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
            UserDefaults.standard.synchronize()

            // Clear App Group UserDefaults
            if let appGroupDefaults = UserDefaults.appGroup {
                appGroupDefaults.removeObject(forKey: languageKey)
                appGroupDefaults.synchronize()
            }

            // Clear cache
            bundleCache.removeAllObjects()

            // Force reset to English without checking UserDefaults
            currentLanguage = "en"
            locale = Locale(identifier: "en")
            bundle = Bundle.main

            // Set the default language in UserDefaults to ensure consistency
            UserDefaults.standard.set("en", forKey: languageKey)
            UserDefaults.standard.synchronize()
            if let appGroupDefaults = UserDefaults.appGroup {
                appGroupDefaults.set("en", forKey: languageKey)
                appGroupDefaults.synchronize()
            }
        }

        private func initializeLanguage() {
            // 1) 이미 사용자가 설정한 언어가 있으면 사용
            if let savedCode = UserDefaults.standard.string(forKey: languageKey) {
                locale = Locale(identifier: savedCode)
                currentLanguage = savedCode
                // Apply the saved language to the app
                applyLanguage(savedCode)
            } else {
                // 2) 첫 실행 시: iOS 언어 확인 후 기본 설정
                let deviceLang = Locale.preferredLanguages.first ?? "en"
                let langCode = if deviceLang.starts(with: "ko") {
                    "ko"
                } else {
                    "en"
                }
                locale = Locale(identifier: langCode)
                currentLanguage = langCode
                UserDefaults.standard.set(langCode, forKey: languageKey)
                // Also save to App Group for widgets
                if let appGroupDefaults = UserDefaults.appGroup {
                    appGroupDefaults.set(langCode, forKey: languageKey)
                    // Force synchronize for immediate cross-process availability
                    appGroupDefaults.synchronize()
                }
                applyLanguage(langCode)
            }
        }
    #endif

    private init() {
        // Configure cache
        bundleCache.countLimit = 10

        // Initialize language
        #if DEBUG
            initializeLanguage()
        #else
            // 1) 이미 사용자가 설정한 언어가 있으면 사용
            if let savedCode = UserDefaults.standard.string(forKey: languageKey) {
                locale = Locale(identifier: savedCode)
                currentLanguage = savedCode
                // Apply the saved language to the app
                applyLanguage(savedCode)
            } else {
                // 2) 첫 실행 시: iOS 언어 확인 후 기본 설정
                let deviceLang = Locale.preferredLanguages.first ?? "en"
                let langCode = if deviceLang.starts(with: "ko") {
                    "ko"
                } else {
                    "en"
                }
                locale = Locale(identifier: langCode)
                currentLanguage = langCode
                UserDefaults.standard.set(langCode, forKey: languageKey)
                // Also save to App Group for widgets
                if let appGroupDefaults = UserDefaults.appGroup {
                    appGroupDefaults.set(langCode, forKey: languageKey)
                    // Force synchronize for immediate cross-process availability
                    appGroupDefaults.synchronize()
                }
                applyLanguage(langCode)
            }
        #endif
    }

    // 사용자가 SettingsView 등에서 바꿨을 때
    public func setLanguage(_ langCode: String) throws {
        guard langCode != currentLanguage else { return }

        // Validate language code
        guard Self.supportedLanguages.contains(langCode) else {
            throw LanguageError.unsupportedLanguage(langCode)
        }

        let validLanguage = langCode

        locale = Locale(identifier: validLanguage)
        currentLanguage = validLanguage
        UserDefaults.standard.set(validLanguage, forKey: languageKey)

        // Also save to App Group for widgets
        if let appGroupDefaults = UserDefaults.appGroup {
            appGroupDefaults.set(validLanguage, forKey: languageKey)
            // Force synchronize for immediate cross-process availability
            appGroupDefaults.synchronize()
        }

        // Apply the language change
        applyLanguage(validLanguage)

        // Post notification for language change
        NotificationCenter.default.post(name: Self.languageDidChangeNotification, object: nil)
    }

    private func applyLanguage(_ langCode: String) {
        // Set the app's language for Bundle localization
        UserDefaults.standard.set([langCode], forKey: "AppleLanguages")
        UserDefaults.standard.synchronize()

        // Update the bundle for dynamic localization with caching
        bundle = getCachedBundle(for: langCode)

        // This allows NSLocalizedString to work with the new language
        // Note: Full app restart is typically needed for complete effect
    }

    private func getCachedBundle(for langCode: String) -> Bundle {
        let cacheKey = NSString(string: langCode)

        // Check cache first
        if let cachedBundle = bundleCache.object(forKey: cacheKey) {
            return cachedBundle
        }

        // Create and cache new bundle
        let bundle: Bundle = if let path = Bundle.main.path(forResource: langCode, ofType: "lproj"),
                                let languageBundle = Bundle(path: path)
        {
            languageBundle
        } else {
            Bundle.main
        }

        bundleCache.setObject(bundle, forKey: cacheKey)
        return bundle
    }

    // Helper method to get localized string
    public func localizedString(for key: String, comment _: String = "") -> String {
        bundle.localizedString(forKey: key, value: key, table: nil)
    }
}

// MARK: - Language Error

public enum LanguageError: LocalizedError {
    case unsupportedLanguage(String)

    public var errorDescription: String? {
        switch self {
        case let .unsupportedLanguage(code):
            "Unsupported language code: \(code). Supported languages: \(LanguageService.supportedLanguages.joined(separator: ", "))"
        }
    }
}
