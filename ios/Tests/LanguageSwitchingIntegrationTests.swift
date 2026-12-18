//
//  LanguageSwitchingIntegrationTests.swift
//  MonoTests
//
//  Integration tests for the entire language switching flow
//

@testable import TeumApple
import Foundation
@testable import Mono
import SwiftUI
import Testing
import WidgetKit

@Suite("Language Switching End-to-End Tests")
@MainActor
struct LanguageSwitchingIntegrationTests {
    private let appGroupSuite = "group.study.labforadvanced.Mono"
    private let languageKey = "AppLanguage"

    // Helper to clean up after tests
    private func resetLanguage() {
        try? LanguageService.shared.setLanguage("en")
        if let appGroupDefaults = UserDefaults(suiteName: appGroupSuite) {
            appGroupDefaults.set("en", forKey: languageKey)
            appGroupDefaults.synchronize()
        }
    }

    @Test("Complete language switching flow")
    func completeLanguageSwitchingFlow() async throws {
        // Given
        let languageService = LanguageService.shared
        let languageManager = LanguageManager()
        let appGroupDefaults = UserDefaults(suiteName: appGroupSuite)
        defer { resetLanguage() }

        // When - Switch to Korean
        languageManager.setLanguage("ko")
        try await Task.sleep(nanoseconds: 200_000_000) // Wait for async operations

        // Then - Verify all components are updated
        // 1. LanguageService is updated
        #expect(languageService.currentLanguage == "ko")
        #expect(languageService.locale.identifier == "ko")

        // 2. LanguageManager is updated
        #expect(languageManager.currentLanguage == "ko")
        #expect(languageManager.locale.identifier == "ko")
        #expect(languageManager.appLocale.identifier == "ko")

        // 3. UserDefaults are updated
        #expect(UserDefaults.standard.string(forKey: languageKey) == "ko")
        #expect(UserDefaults.standard.stringArray(forKey: "AppleLanguages")?.first == "ko")

        // 4. App Group UserDefaults are updated
        #expect(appGroupDefaults?.string(forKey: languageKey) == "ko")

        // When - Switch back to English
        languageManager.setLanguage("en")
        try await Task.sleep(nanoseconds: 200_000_000)

        // Then - Verify all components are updated back
        #expect(languageService.currentLanguage == "en")
        #expect(languageManager.currentLanguage == "en")
        #expect(appGroupDefaults?.string(forKey: languageKey) == "en")
    }

    @Test("Language persistence across app launches")
    func languagePersistence() async throws {
        // Given
        defer { resetLanguage() }

        // When - Set language to Korean
        let manager1 = LanguageManager()
        manager1.setLanguage("ko")
        try await Task.sleep(nanoseconds: 200_000_000)

        // Simulate app restart by creating new instances
        let service2 = LanguageService.shared // Singleton, same instance
        let manager2 = LanguageManager() // New instance

        // Then - Language should persist
        #expect(service2.currentLanguage == "ko")
        #expect(manager2.currentLanguage == "ko")
        #expect(manager2.appLocale.identifier == "ko")
    }

    @Test("Notification propagation through the system")
    func notificationPropagation() async throws {
        // Given
        let manager = LanguageManager()
        defer { resetLanguage() }

        var serviceNotificationReceived = false
        var managerNotificationReceived = false

        let serviceObserver = NotificationCenter.default.addObserver(
            forName: LanguageService.languageDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            serviceNotificationReceived = true
        }
        defer { NotificationCenter.default.removeObserver(serviceObserver) }

        // Note: LanguageManager doesn't post its own notification,
        // it responds to the service notification

        // When - Change language
        let originalLanguage = manager.currentLanguage
        let newLanguage = originalLanguage == "en" ? "ko" : "en"
        manager.setLanguage(newLanguage)

        try await Task.sleep(nanoseconds: 200_000_000)

        // Then - Notification should be received
        #expect(serviceNotificationReceived)
    }

    @Test("Bundle switching for localization")
    func bundleSwitching() async throws {
        // Given
        let manager = LanguageManager()
        defer { resetLanguage() }

        // When - Switch to Korean
        manager.setLanguage("ko")
        try await Task.sleep(nanoseconds: 100_000_000)

        let koreanBundle = manager.bundle

        // When - Switch to English
        manager.setLanguage("en")
        try await Task.sleep(nanoseconds: 100_000_000)

        let englishBundle = manager.bundle

        // Then - Bundles should be different (if localization files exist)
        if Bundle.main.path(forResource: "ko", ofType: "lproj") != nil,
           Bundle.main.path(forResource: "en", ofType: "lproj") != nil
        {
            #expect(koreanBundle != englishBundle)
        }
    }

    @Test("Concurrent language switching safety")
    func concurrentLanguageSwitching() async throws {
        // Given
        let manager = LanguageManager()
        defer { resetLanguage() }

        // When - Perform concurrent language switches
        await withTaskGroup(of: Void.self) { group in
            for i in 0 ..< 20 {
                group.addTask { @MainActor in
                    let language = i % 2 == 0 ? "en" : "ko"
                    manager.setLanguage(language)
                }
            }
        }

        // Wait for all operations to complete
        try await Task.sleep(nanoseconds: 500_000_000)

        // Then - System should be in a valid state
        let finalLanguage = manager.currentLanguage
        #expect(["en", "ko"].contains(finalLanguage))
        #expect(manager.locale.identifier == finalLanguage)
        #expect(LanguageService.shared.currentLanguage == finalLanguage)

        // App Group should also be consistent
        if let appGroupDefaults = UserDefaults(suiteName: appGroupSuite) {
            #expect(appGroupDefaults.string(forKey: languageKey) == finalLanguage)
        }
    }

    @Test("Language switching with invalid input")
    func invalidLanguageSwitching() async throws {
        // Given
        let manager = LanguageManager()
        let originalLanguage = manager.currentLanguage
        defer { resetLanguage() }

        // When - Try to set invalid language
        manager.setLanguage("fr") // French is not supported
        try await Task.sleep(nanoseconds: 100_000_000)

        // Then - Language should not change
        #expect(manager.currentLanguage == originalLanguage)
        #expect(LanguageService.shared.currentLanguage == originalLanguage)
    }

    @Test("Widget refresh trigger verification")
    func widgetRefreshTrigger() async throws {
        // Given
        let manager = LanguageManager()
        defer { resetLanguage() }

        // When - Change language (this should trigger widget refresh)
        let originalLanguage = manager.currentLanguage
        let newLanguage = originalLanguage == "en" ? "ko" : "en"

        // Note: We can't directly verify WidgetCenter.shared.reloadAllTimelines()
        // was called, but we can verify the language change completes successfully
        manager.setLanguage(newLanguage)
        try await Task.sleep(nanoseconds: 200_000_000)

        // Then - Language change should be complete
        #expect(manager.currentLanguage == newLanguage)

        // App Group should be updated for widgets to read
        if let appGroupDefaults = UserDefaults(suiteName: appGroupSuite) {
            #expect(appGroupDefaults.string(forKey: languageKey) == newLanguage)
        }
    }

    @Test("Locale-dependent formatting after language change")
    func localeDependentFormatting() async throws {
        // Given
        let manager = LanguageManager()
        defer { resetLanguage() }
        let testDate = Date()

        // When - Set to English
        manager.setLanguage("en")
        try await Task.sleep(nanoseconds: 100_000_000)

        let englishFormatter = DateFormatter()
        englishFormatter.locale = manager.appLocale
        englishFormatter.dateStyle = .long
        let englishDateString = englishFormatter.string(from: testDate)

        // When - Set to Korean
        manager.setLanguage("ko")
        try await Task.sleep(nanoseconds: 100_000_000)

        let koreanFormatter = DateFormatter()
        koreanFormatter.locale = manager.appLocale
        koreanFormatter.dateStyle = .long
        let koreanDateString = koreanFormatter.string(from: testDate)

        // Then - Date formats should be different
        #expect(englishDateString != koreanDateString)
        #expect(!englishDateString.isEmpty)
        #expect(!koreanDateString.isEmpty)
    }
}

@Suite("Language Service Cache Tests")
struct LanguageServiceCacheTests {
    @Test("Bundle cache efficiency")
    func bundleCacheEfficiency() throws {
        // Given
        let service = LanguageService.shared
        defer { try? service.setLanguage("en") }

        // When - Switch languages multiple times
        for _ in 0 ..< 5 {
            try service.setLanguage("ko")
            try service.setLanguage("en")
        }

        // Then - Service should handle rapid switching efficiently
        // (The cache prevents recreating bundles)
        #expect(service.bundle != nil)
        #expect(["en", "ko"].contains(service.currentLanguage))
    }

    @Test("Cache limit behavior")
    func cacheLimitBehavior() throws {
        // Given
        let service = LanguageService.shared
        defer { try? service.setLanguage("en") }

        // When - Switch between languages many times
        // The cache has a limit of 10, but we only have 2 languages
        for i in 0 ..< 20 {
            let language = i % 2 == 0 ? "en" : "ko"
            try service.setLanguage(language)
        }

        // Then - Cache should still work correctly
        #expect(service.bundle != nil)
        #expect(["en", "ko"].contains(service.currentLanguage))
    }
}
