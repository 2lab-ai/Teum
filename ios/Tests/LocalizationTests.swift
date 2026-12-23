//
//  LocalizationTests.swift
//  MonoTests
//
//  Test to verify localization keys are properly defined
//

import Foundation
import Testing

@Suite("Localization Tests")
struct LocalizationTests {
    @Test("All new localization keys are defined")
    func newLocalizationKeys() async throws {
        // Test all the new keys we added
        let newKeys = [
            // Common Actions - Extended
            "action_copy",
            "action_edit",
            "action_delete",
            "action_copy_group",
            "action_copy_individual",
            "action_next",
            "action_get_started",

            // Transcription Status
            "transcription_pending",
            "transcription_processing",
            "transcription_completed",
            "transcription_failed",

            // Time Visualization
            "time_range_last_week",
            "time_range_last_month",
            "time_range_last_3_months",
            "time_range_picker",
            "activity_patterns_title",
            "activity_weekly_rhythm",
            "activity_tap_details",
            "activity_level",
            "activity_less",
            "activity_more",
            "activity_your_patterns",
            "activity_power_hours",
            "activity_steady_rhythm",
            "activity_variable_schedule",

            // Time Periods
            "time_period_morning",
            "time_period_afternoon",
            "time_period_evening",
            "time_period_night",

            // Weekdays
            "weekday_mon",
            "weekday_tue",
            "weekday_wed",
            "weekday_thu",
            "weekday_fri",
            "weekday_sat",
            "weekday_sun",

            // D-Day
            "dday_no_items",
            "dday_tap_to_create",
            "dday_create_button",
            "dday_color_section",
            "dday_color_option",

            // Notes Calendar
            "calendar_today",
            "calendar_add_note_placeholder",

            // Tutorial
            "tutorial_customize_title",
            "tutorial_customize_description",
            "tutorial_sync_title",
            "tutorial_sync_description",
        ]

        // Test English localization
        let enBundle = Bundle(path: Bundle.main.path(forResource: "en", ofType: "lproj") ?? "") ?? Bundle.main

        for key in newKeys {
            let localizedString = NSLocalizedString(key, bundle: enBundle, comment: "")
            // If the key is not found, NSLocalizedString returns the key itself
            #expect(localizedString != key, "Missing English localization for key: \(key)")
        }

        // Test Korean localization
        let koBundle = Bundle(path: Bundle.main.path(forResource: "ko", ofType: "lproj") ?? "") ?? Bundle.main

        for key in newKeys {
            let localizedString = NSLocalizedString(key, bundle: koBundle, comment: "")
            // If the key is not found, NSLocalizedString returns the key itself
            #expect(localizedString != key, "Missing Korean localization for key: \(key)")
        }
    }

    @Test("Every English key has a Korean translation")
    func koreanCoversEnglish() throws {
        let missing = try Set(keys("en")).subtracting(keys("ko"))
        #expect(missing.isEmpty, "\(missing.sorted())")
    }

    private func keys(_ language: String) throws -> [String] {
        let url = try #require(Bundle.main.url(
            forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: language
        ))
        return try Array(#require(NSDictionary(contentsOf: url) as? [String: String]).keys)
    }
}
