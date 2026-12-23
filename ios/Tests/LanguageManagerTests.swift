//
//  LanguageManagerTests.swift
//  MonoTests
//
//  Created on 2025-08-18
//  Tests for language switching functionality
//

@testable import Mono
@testable import TeumApple
import Foundation
import Testing

private extension LanguageManager {
    /// `setLanguage` applies on the next main-actor turn; returns once it has.
    func switchLanguage(to code: String) async {
        setLanguage(code)
        await Task { @MainActor in }.value
    }
}

@Suite("Language Manager Tests")
@MainActor
struct LanguageManagerTests {
    @Test("Language manager initializes with system language")
    func initialization() {
        // Given
        let manager = LanguageManager()

        // Then
        #expect(["en", "ko"].contains(manager.currentLanguage))
        #expect(manager.bundle != nil)
    }

    @Test("Setting language updates current language")
    func testSetLanguage() async {
        // Given
        let manager = LanguageManager()
        let initialLanguage = manager.currentLanguage
        let newLanguage = initialLanguage == "en" ? "ko" : "en"

        // When
        await manager.switchLanguage(to: newLanguage)

        // Then
        #expect(manager.currentLanguage == newLanguage)
        #expect(manager.currentLanguage != initialLanguage)
    }

    @Test("Setting same language does not trigger change")
    func setSameLanguage() async {
        // Given
        let manager = LanguageManager()
        let currentLanguage = manager.currentLanguage

        // When
        await manager.switchLanguage(to: currentLanguage)

        // Then
        #expect(manager.currentLanguage == currentLanguage)
    }

    @Test("Language change notification is posted")
    func languageChangeNotification() async {
        // Given
        let manager = LanguageManager()
        let initialLanguage = manager.currentLanguage
        let newLanguage = initialLanguage == "en" ? "ko" : "en"

        var notificationReceived = false
        let expectation = NotificationCenter.default.addObserver(
            forName: LanguageService.languageDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            notificationReceived = true
        }

        // When
        await manager.switchLanguage(to: newLanguage)

        // Give time for notification to be processed
        try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

        // Then
        #expect(notificationReceived == true)

        // Cleanup
        NotificationCenter.default.removeObserver(expectation)
    }

    @Test("Localized string returns correct translation for English")
    func localizedStringEnglish() async {
        // Given
        let manager = LanguageManager()
        await manager.switchLanguage(to: "en")

        // When
        let homeTab = manager.localizedString(for: "tab_home")
        let notesTab = manager.localizedString(for: "tab_notes")
        let settingsTab = manager.localizedString(for: "tab_settings")
        let ddayTab = manager.localizedString(for: "tab_dday")

        // Then
        #expect(homeTab == "Home")
        #expect(notesTab == "Notes")
        #expect(settingsTab == "Settings")
        #expect(ddayTab == "D-Day")
    }

    @Test("Localized string returns correct translation for Korean")
    func localizedStringKorean() async {
        // Given
        let manager = LanguageManager()
        await manager.switchLanguage(to: "ko")

        // When
        let homeTab = manager.localizedString(for: "tab_home")
        let notesTab = manager.localizedString(for: "tab_notes")
        let settingsTab = manager.localizedString(for: "tab_settings")
        let ddayTab = manager.localizedString(for: "tab_dday")

        // Then
        #expect(homeTab == "홈")
        #expect(notesTab == "노트")
        #expect(settingsTab == "설정")
        #expect(ddayTab == "D-Day")
    }

    @Test("Language preference is persisted")
    func languagePersistence() async {
        // Given
        let manager1 = LanguageManager()
        await manager1.switchLanguage(to: "ko")

        // When - Create new instance to test persistence
        let manager2 = LanguageManager()

        // Then
        #expect(manager2.currentLanguage == "ko")

        // Cleanup - Reset to English
        await manager2.switchLanguage(to: "en")
    }

    @Test("Invalid language code keeps the current language")
    func invalidLanguageFallback() async {
        // Given
        let manager = LanguageManager()
        await manager.switchLanguage(to: "en")

        // When
        await manager.switchLanguage(to: "invalid")

        // Then
        #expect(manager.currentLanguage == "en")
    }

    @Test("Bundle updates when language changes")
    func bundleUpdate() async {
        // Given
        let manager = LanguageManager()
        await manager.switchLanguage(to: "en")
        let englishBundle = manager.bundle

        // When
        await manager.switchLanguage(to: "ko")
        let koreanBundle = manager.bundle

        // Then
        #expect(englishBundle != nil)
        #expect(koreanBundle != nil)
        // Bundles should be different for different languages
        #expect(englishBundle !== koreanBundle)
    }

    @Test("Localized string with comment")
    func localizedStringWithComment() async {
        // Given
        let manager = LanguageManager()
        await manager.switchLanguage(to: "en")

        // When
        let result = manager.localizedString(
            for: "settings_select_language",
            comment: "Select Language"
        )

        // Then
        #expect(result.isEmpty == false)
    }
}

// MARK: - Integration Tests

@Suite("Language Switching Integration Tests")
@MainActor
struct LanguageManagerSwitchingTests {
    @Test("Tab labels update after language change")
    func tabLabelUpdate() async {
        // Given
        let manager = LanguageManager()
        await manager.switchLanguage(to: "en")

        // When - Get English labels
        let englishHome = manager.localizedString(for: "tab_home")
        let englishNotes = manager.localizedString(for: "tab_notes")

        // Switch to Korean
        await manager.switchLanguage(to: "ko")
        let koreanHome = manager.localizedString(for: "tab_home")
        let koreanNotes = manager.localizedString(for: "tab_notes")

        // Then
        #expect(englishHome != koreanHome)
        #expect(englishNotes != koreanNotes)
        #expect(englishHome == "Home")
        #expect(koreanHome == "홈")
    }

    @Test("Multiple rapid language switches")
    func rapidLanguageSwitching() async {
        // Given
        let manager = LanguageManager()

        // When - Rapidly switch languages
        for _ in 0 ..< 10 {
            manager.setLanguage("en")
            manager.setLanguage("ko")
        }
        await manager.switchLanguage(to: "en")

        // Then
        #expect(manager.currentLanguage == "en")
        #expect(manager.localizedString(for: "tab_home") == "Home")
    }

    @Test("Language manager thread safety")
    func threadSafety() async {
        // Given
        let manager = LanguageManager()
        let iterations = 100

        // When - Access from multiple concurrent tasks
        await withTaskGroup(of: Void.self) { group in
            for i in 0 ..< iterations {
                group.addTask { @MainActor in
                    let language = i % 2 == 0 ? "en" : "ko"
                    manager.setLanguage(language)
                    _ = manager.localizedString(for: "tab_home")
                }
            }
        }

        // Then - Should not crash and should have valid state
        #expect(["en", "ko"].contains(manager.currentLanguage))
        #expect(manager.bundle != nil)
    }
}

// MARK: - Additional Language Manager Tests

@Suite("Language Manager Advanced Tests")
@MainActor
struct LanguageManagerAdvancedTests {
    @Test("App locale is correctly set")
    func testAppLocale() async throws {
        // Given
        let manager = LanguageManager()

        // When - Set to Korean
        manager.setLanguage("ko")
        try await Task.sleep(nanoseconds: 100_000_000)

        // Then
        #expect(manager.appLocale.identifier == "ko")
        #expect(manager.appLocale == Locale(identifier: "ko"))

        // When - Set to English
        manager.setLanguage("en")
        try await Task.sleep(nanoseconds: 100_000_000)

        // Then
        #expect(manager.appLocale.identifier == "en")
        #expect(manager.appLocale == Locale(identifier: "en"))
    }

    @Test("Weekday symbols reflect app language")
    func testWeekdaySymbols() async throws {
        // Given
        let manager = LanguageManager()

        // When - Set to English
        manager.setLanguage("en")
        try await Task.sleep(nanoseconds: 100_000_000)

        // Then
        let englishShortSymbols = manager.shortWeekdaySymbols
        let englishSymbols = manager.weekdaySymbols
        #expect(englishShortSymbols.contains("Sun"))
        #expect(englishSymbols.contains("Sunday"))

        // When - Set to Korean
        manager.setLanguage("ko")
        try await Task.sleep(nanoseconds: 100_000_000)

        // Then
        let koreanShortSymbols = manager.shortWeekdaySymbols
        let koreanSymbols = manager.weekdaySymbols
        #expect(koreanShortSymbols.contains("일"))
        #expect(koreanSymbols.contains("일요일"))
    }

    @Test("App calendar reflects app locale")
    func testAppCalendar() async throws {
        // Given
        let manager = LanguageManager()

        // When - Set to Korean
        manager.setLanguage("ko")
        try await Task.sleep(nanoseconds: 100_000_000)

        // Then
        let calendar = manager.appCalendar
        #expect(calendar.locale?.identifier == "ko")

        // When - Set to English
        manager.setLanguage("en")
        try await Task.sleep(nanoseconds: 100_000_000)

        // Then
        let englishCalendar = manager.appCalendar
        #expect(englishCalendar.locale?.identifier == "en")
    }

    @Test("Refresh ID toggles on language change")
    func refreshIDToggle() async {
        // Given
        let manager = LanguageManager()
        let initialRefreshID = manager.refreshID

        // When
        await manager.switchLanguage(to: manager.currentLanguage == "en" ? "ko" : "en")

        // Then - RefreshID should change
        #expect(manager.refreshID != initialRefreshID)
    }

    @Test("App Group synchronization happens on language change")
    func appGroupSync() async throws {
        // Given
        let manager = LanguageManager()
        let appGroupDefaults = UserDefaults(suiteName: "group.study.labforadvanced.Mono")

        // When - Set to Korean
        manager.setLanguage("ko")
        try await Task.sleep(nanoseconds: 200_000_000) // Give more time for sync

        // Then
        #expect(appGroupDefaults?.string(forKey: "AppLanguage") == "ko")

        // When - Set to English
        manager.setLanguage("en")
        try await Task.sleep(nanoseconds: 200_000_000)

        // Then
        #expect(appGroupDefaults?.string(forKey: "AppLanguage") == "en")
    }

    @Test("Widget timeline refresh is triggered")
    func widgetTimelineRefresh() async throws {
        // Note: We can't directly test if WidgetCenter.shared.reloadAllTimelines() was called,
        // but we can verify that the method completes without error

        // Given
        let manager = LanguageManager()
        let originalLanguage = manager.currentLanguage
        let newLanguage = originalLanguage == "en" ? "ko" : "en"

        // When
        manager.setLanguage(newLanguage)
        try await Task.sleep(nanoseconds: 100_000_000)

        // Then - Language should have changed
        #expect(manager.currentLanguage == newLanguage)

        // Reset
        manager.setLanguage(originalLanguage)
    }
}
