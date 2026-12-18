//
//  SettingsView.swift
//  App
//
import AVFoundation
import TeumApple
import SwiftUI
import WidgetKit

#if EXTENSION
    // Minimal SettingsView for widget extension
    struct SettingsView: View {
        var body: some View {
            EmptyView()
        }
    }

#else

    struct SettingsView: View {
        // Widget Settings
        @State private var sundayColorChoice: ColorChoice = .none
        @State private var ddayColorChoice: ColorChoice = .none
        @State private var showTodayTriangle: Bool = true
        @State private var showDDayRing: Bool = true
        @State private var showMonthIndicators: Bool = false
        @State private var showWeekendSeparators: Bool = false
        @State private var showFirstDayLabels: Bool = false
        @State private var showSaturdaySeparator: Bool = true
        @State private var showSundaySeparator: Bool = true
        @State private var weekendSeparatorStyle: String = "solid"
        @State private var weekendSeparatorColorChoice: ColorChoice = .gray
        @State private var weekStartsMonday: Bool = true

        // Compact Group Settings
        @State private var compactGroupEnabled: Bool = true
        @State private var compactGroupCharLimit: Int = 280
        @State private var compactGroupTimeGap: Int = 30

        var body: some View {
            NavigationStack {
                Form {
                    GitHubSection()

                    // Language Section
                    LanguageSection()

                    // Theme Section
                    ThemeSection()

                    // Calendar Section
                    CalendarSection()

                    // Voice Recording Section
                    VoiceRecordingSection()

                    // Note Display Section
                    NoteDisplaySection(
                        compactGroupEnabled: $compactGroupEnabled,
                        compactGroupCharLimit: $compactGroupCharLimit,
                        compactGroupTimeGap: $compactGroupTimeGap,
                        onSave: saveColorPreferences
                    )

                    // Data Management Section
                    DataManagementSection()

                    // Widget Settings
                    WidgetSection(
                        sundayColorChoice: $sundayColorChoice,
                        ddayColorChoice: $ddayColorChoice,
                        showTodayTriangle: $showTodayTriangle,
                        showDDayRing: $showDDayRing,
                        showMonthIndicators: $showMonthIndicators,
                        showWeekendSeparators: $showWeekendSeparators,
                        showFirstDayLabels: $showFirstDayLabels,
                        showSaturdaySeparator: $showSaturdaySeparator,
                        showSundaySeparator: $showSundaySeparator,
                        weekendSeparatorStyle: $weekendSeparatorStyle,
                        weekendSeparatorColorChoice: $weekendSeparatorColorChoice,
                        weekStartsMonday: $weekStartsMonday,
                        onSave: saveColorPreferences
                    )

                    // Help & Support Section
                    HelpSection()

                    // Privacy Section
                    PrivacySection()

                    // About Section
                    AboutSection()
                }
                .navigationTitle(Text(NSLocalizedString("settings_title", comment: "")))
                .listSectionSpacing(18)
                .scrollContentBackground(.hidden)
                .background(Color("backgroundSecondary"))
            }
            .onAppear {
                loadColorPreferences()
            }
            .onDisappear {
                saveColorPreferences()
            }
        }

        // MARK: - Helper Methods

        private func loadColorPreferences() {
            let defaults = UserDefaults.appGroup ?? .standard

            // Color choices
            if let rawChoice = defaults.string(forKey: SharedSettingsKey.sundayColorChoice),
               let choice = ColorChoice(rawValue: rawChoice)
            {
                sundayColorChoice = choice
            }

            if let rawChoice = defaults.string(forKey: SharedSettingsKey.ddayColorChoice),
               let choice = ColorChoice(rawValue: rawChoice)
            {
                ddayColorChoice = choice
            }

            // Boolean preferences
            showTodayTriangle = SharedSettings.showTodayTriangle
            showDDayRing = SharedSettings.showDDayRing
            showMonthIndicators = SharedSettings.showMonthIndicators
            showWeekendSeparators = SharedSettings.showWeekendSeparators
            showFirstDayLabels = SharedSettings.showFirstDayLabels

            // Weekend settings
            showSaturdaySeparator = SharedSettings.showSaturdaySeparator
            showSundaySeparator = SharedSettings.showSundaySeparator
            weekendSeparatorStyle = SharedSettings.weekendSeparatorStyle

            if let rawChoice = defaults.string(forKey: SharedSettingsKey.weekendSeparatorColor),
               let choice = ColorChoice(rawValue: rawChoice)
            {
                weekendSeparatorColorChoice = choice
            }

            // Compact group settings
            compactGroupEnabled = SharedSettings.compactGroupEnabled
            compactGroupCharLimit = SharedSettings.compactGroupCharLimit
            compactGroupTimeGap = SharedSettings.compactGroupTimeGap

            // Week widget settings
            weekStartsMonday = SharedSettings.weekStartsMonday
        }

        private func saveColorPreferences() {
            let defaults = UserDefaults.appGroup ?? .standard

            // Color choices
            defaults.set(sundayColorChoice.rawValue, forKey: SharedSettingsKey.sundayColorChoice)
            defaults.set(ddayColorChoice.rawValue, forKey: SharedSettingsKey.ddayColorChoice)

            // Boolean preferences
            defaults.set(showTodayTriangle, forKey: SharedSettingsKey.showTodayTriangle)
            defaults.set(showDDayRing, forKey: SharedSettingsKey.showDDayRing)
            defaults.set(showMonthIndicators, forKey: SharedSettingsKey.showMonthIndicators)
            defaults.set(showWeekendSeparators, forKey: SharedSettingsKey.showWeekendSeparators)
            defaults.set(showFirstDayLabels, forKey: SharedSettingsKey.showFirstDayLabels)

            // Weekend separator settings
            defaults.set(showSaturdaySeparator, forKey: SharedSettingsKey.showSaturdaySeparator)
            defaults.set(showSundaySeparator, forKey: SharedSettingsKey.showSundaySeparator)
            defaults.set(weekendSeparatorStyle, forKey: SharedSettingsKey.weekendSeparatorStyle)
            defaults.set(weekendSeparatorColorChoice.rawValue, forKey: SharedSettingsKey.weekendSeparatorColor)

            // Compact group settings
            defaults.set(compactGroupEnabled, forKey: SharedSettingsKey.compactGroupEnabled)
            defaults.set(compactGroupCharLimit, forKey: SharedSettingsKey.compactGroupCharLimit)
            defaults.set(compactGroupTimeGap, forKey: SharedSettingsKey.compactGroupTimeGap)

            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // Preview
    struct SettingsView_Previews: PreviewProvider {
        static var previews: some View {
            SettingsView()
                .inject(AppContainer())
        }
    }

#endif // !EXTENSION
