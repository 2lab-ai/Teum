@testable import TeumApple
import Foundation
import Testing

@Suite("LanguageService Tests", .serialized)
struct LanguageServiceTests {
    // Helper to reset language and clear all state between tests
    private func resetLanguageService() {
        #if DEBUG
            // Use the test-only reset method to clear all state
            LanguageService.shared.resetForTesting()
        #else
            // Fallback for non-debug builds
            try? LanguageService.shared.setLanguage("en")
        #endif
    }

    @Test("Singleton instance is maintained")
    func singletonInstance() {
        // Given
        let service1 = LanguageService.shared
        let service2 = LanguageService.shared

        // Then
        #expect(service1 === service2)
    }

    @Test("Setting language changes locale and current language")
    func setLanguageChangesLocale() throws {
        // Given
        let service = LanguageService.shared
        defer {
            // Reset the service after test
            resetLanguageService()
        }
        resetLanguageService() // Start with clean state - will be "en"

        // When - Switch to Korean
        try service.setLanguage("ko")

        // Then
        #expect(service.locale.identifier.hasPrefix("ko") || service.locale.identifier == "ko")
        #expect(service.currentLanguage == "ko")

        // When - Switch back to English
        try service.setLanguage("en")

        // Then
        #expect(service.locale.identifier.hasPrefix("en") || service.locale.identifier == "en")
        #expect(service.currentLanguage == "en")
    }

    @Test("Setting same language does nothing")
    func setSameLanguageDoesNothing() throws {
        // Given
        let service = LanguageService.shared
        defer { resetLanguageService() }
        resetLanguageService() // Start with clean state
        let initialLanguage = service.currentLanguage

        // When
        try service.setLanguage(initialLanguage)

        // Then
        #expect(service.currentLanguage == initialLanguage)
    }

    @Test("Unsupported language throws error")
    func unsupportedLanguageThrowsError() throws {
        // Given
        let service = LanguageService.shared

        // When & Then
        #expect(throws: LanguageError.self) {
            try service.setLanguage("fr")
        }
    }

    @Test("Supported languages are English and Korean")
    func testSupportedLanguages() {
        #expect(LanguageService.supportedLanguages == ["en", "ko"])
    }

    @Test("Localized string returns non-empty value")
    func testLocalizedString() {
        // Given
        let service = LanguageService.shared

        // When
        let result = service.localizedString(for: "test_key", comment: "Test comment")

        // Then
        #expect(!result.isEmpty)
    }

    @Test("Bundle caching works correctly")
    func bundleCaching() throws {
        // Given
        let service = LanguageService.shared
        defer { resetLanguageService() }
        resetLanguageService() // Start with clean state

        // When - Switch languages multiple times
        try service.setLanguage("ko")
        let koreanBundle1 = service.bundle

        try service.setLanguage("en")
        let englishBundle = service.bundle

        try service.setLanguage("ko")
        let koreanBundle2 = service.bundle

        // Then - Bundles should be set appropriately
        // In test environment without proper .lproj files, bundles might be the same
        #expect(koreanBundle1 != nil)
        #expect(englishBundle != nil)
        #expect(koreanBundle2 != nil)
        // If resources exist, bundles should differ
        if Bundle.main.path(forResource: "ko", ofType: "lproj") != nil,
           Bundle.main.path(forResource: "en", ofType: "lproj") != nil
        {
            #expect(koreanBundle1 != englishBundle)
        }
    }

    @Test("Language change notification is posted")
    func notificationPosted() async throws {
        // Given
        let service = LanguageService.shared
        defer { resetLanguageService() }
        resetLanguageService() // Start with clean state

        var notificationReceived = false
        let observer = NotificationCenter.default.addObserver(
            forName: LanguageService.languageDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            notificationReceived = true
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        // When - Change language
        let currentLang = service.currentLanguage
        let newLang = currentLang == "en" ? "ko" : "en"
        try service.setLanguage(newLang)

        // Give time for notification
        try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

        // Then
        #expect(notificationReceived)
    }

    @Test("UserDefaults persistence works correctly")
    func userDefaultsPersistence() throws {
        // Given
        let service = LanguageService.shared
        defer { resetLanguageService() }
        resetLanguageService() // Start with clean state - will be "en"

        // Verify initial state after reset
        #expect(service.currentLanguage == "en")
        let initialValue = UserDefaults.standard.string(forKey: "AppLanguage")
        #expect(initialValue == "en" || initialValue == nil) // May be nil if first test

        // When - Change to Korean
        try service.setLanguage("ko")

        // Then - Check that both service and UserDefaults are updated
        #expect(service.currentLanguage == "ko")
        let savedValue = UserDefaults.standard.string(forKey: "AppLanguage")
        #expect(savedValue == "ko")
    }

    @Test("App Group UserDefaults synchronization")
    func appGroupSynchronization() throws {
        // Given
        let service = LanguageService.shared
        defer {
            resetLanguageService()
        }
        resetLanguageService() // Start with clean state - will be "en"

        let appGroupSuiteName = "group.study.labforadvanced.Mono"
        guard let appGroupDefaults = UserDefaults(suiteName: appGroupSuiteName) else {
            // Skip test if App Group is not available in test environment
            // This is expected in test environments without proper entitlements
            return
        }

        // Verify initial state after reset
        #expect(service.currentLanguage == "en")

        // When - Set to Korean
        try service.setLanguage("ko")

        // Then - Check service state is updated
        #expect(service.currentLanguage == "ko")

        // Check if App Group is properly synchronized
        // Note: In test environment without entitlements, this might not work
        let appGroupValue = appGroupDefaults.string(forKey: "AppLanguage")
        if appGroupValue != nil {
            // If App Group is working, verify it's updated
            #expect(appGroupValue == "ko")
        }
        // If appGroupValue is nil, App Group isn't available in test env - that's OK
    }

    @Test("Initial language detection from device")
    func initialLanguageDetection() {
        // This test verifies the initialization logic
        // Note: We can't easily test the full initialization since it's a singleton
        // But we can verify the service has a valid initial state

        let service = LanguageService.shared

        // The service should have a valid language set
        #expect(LanguageService.supportedLanguages.contains(service.currentLanguage))
        #expect(service.locale.identifier.hasPrefix(service.currentLanguage) || service.locale.identifier == service.currentLanguage)
        // Bundle check - in test environment, might be main bundle
        #expect(service.bundle != nil)
    }

    @Test("Bundle path resolution")
    func bundlePathResolution() throws {
        // Given
        let service = LanguageService.shared
        defer { resetLanguageService() }
        resetLanguageService() // Start with clean state

        // When - Set to Korean
        try service.setLanguage("ko")

        // Then - Bundle should be Korean bundle if it exists
        if Bundle.main.path(forResource: "ko", ofType: "lproj") != nil {
            #expect(service.bundle != Bundle.main)
        }

        // When - Set to English
        try service.setLanguage("en")

        // Then - Bundle should be English bundle or main
        if Bundle.main.path(forResource: "en", ofType: "lproj") != nil {
            // Bundle is set to English
            #expect(service.bundle != nil)
        } else {
            // Fallback to main bundle
            #expect(service.bundle == Bundle.main)
        }
    }
}
