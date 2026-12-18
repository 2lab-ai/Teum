//
//  CalendarSection.swift
//  App
//

import TeumApple
import SwiftUI

#if !EXTENSION

    // MARK: - Calendar Settings Section

    struct CalendarSection: View {
        @EnvironmentObject var languageManager: LanguageManager
        @EnvironmentObject private var holidayService: HolidayService

        var body: some View {
            Section(NSLocalizedString("settings_section_calendar", comment: "")) {
                HStack {
                    Image(systemName: "calendar")
                    Picker(NSLocalizedString("settings_holiday_country", comment: ""), selection: Binding(
                        get: { holidayService.selectedCountry },
                        set: { holidayService.selectCountry($0) }
                    )) {
                        ForEach(holidayService.availableCountries, id: \.code) { country in
                            Text(country.name).tag(country.code)
                        }
                    }
                    .pickerStyle(.menu)
                }

                Text(NSLocalizedString("settings_holiday_description", comment: ""))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

#endif
