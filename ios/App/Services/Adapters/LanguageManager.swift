//
//  LanguageManager.swift
//  App
//
//  UI Adapter for LanguageService - Provides ObservableObject for SwiftUI
//

import TeumApple
import Combine
import TeumCore
import Foundation
import SwiftUI
import WidgetKit

/// UI adapter for LanguageService that provides ObservableObject conformance
/// Ensures all UI updates happen on the main thread
@MainActor
public final class LanguageManager: ObservableObject {
    @Published public var locale: Locale
    @Published public var currentLanguage: String
    @Published public var bundle: Bundle
    @Published private var refreshToggle = false // Use toggle instead of UUID for memory efficiency

    /// The app's locale based on user-selected language
    /// Use this instead of Locale.current for all DateFormatters and Calendar instances
    public var appLocale: Locale {
        Locale(identifier: currentLanguage)
    }

    private let languageService = LanguageService.shared
    private var cancellables = Set<AnyCancellable>()

    public init() {
        // Initialize from service
        locale = languageService.locale
        currentLanguage = languageService.currentLanguage
        bundle = languageService.bundle

        // Listen for language changes
        NotificationCenter.default
            .publisher(for: LanguageService.languageDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.updateFromService()
                }
            }
            .store(in: &cancellables)
    }

    /// Set the app language (thread-safe for UI)
    public func setLanguage(_ langCode: String) {
        Task { @MainActor in
            do {
                try languageService.setLanguage(langCode)
                updateFromService()

                // Force synchronize App Group UserDefaults for immediate widget availability
                if let appGroupDefaults = UserDefaults.appGroup {
                    appGroupDefaults.synchronize()
                }

                // Force widget refresh after language change
                // This will cause widgets to rebuild their timelines with the new language
                WidgetCenter.shared.reloadAllTimelines()
            } catch {
                MonoLogger.userInterface.error("Failed to set language: \(error.localizedDescription)")
                // Could show an alert here if needed
            }
        }
    }

    /// Update published properties from service
    private func updateFromService() {
        locale = languageService.locale
        currentLanguage = languageService.currentLanguage
        bundle = languageService.bundle
        // Toggle to force view refresh without creating new UUIDs
        refreshToggle.toggle()
    }

    /// Helper method to get localized string
    public func localizedString(for key: String, comment: String = "") -> String {
        languageService.localizedString(for: key, comment: comment)
    }

    /// Get the refresh ID for view updates (uses toggle instead of UUID)
    public var refreshID: Bool {
        refreshToggle
    }

    /// Get localized weekday symbols using app's selected language
    public var shortWeekdaySymbols: [String] {
        var calendar = Calendar.current
        calendar.locale = appLocale
        return calendar.shortWeekdaySymbols
    }

    /// Get localized weekday symbols using app's selected language
    public var weekdaySymbols: [String] {
        var calendar = Calendar.current
        calendar.locale = appLocale
        return calendar.weekdaySymbols
    }

    /// Create a calendar with app's locale
    public var appCalendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = appLocale
        return calendar
    }
}
