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
                Picker(selection: Binding(
                    get: { holidayService.selectedCountry },
                    set: { holidayService.selectCountry($0) }
                )) {
                    ForEach(holidayService.availableCountries, id: \.code) { country in
                        Text(languageManager.appLocale.localizedString(forRegionCode: country.code) ?? country.name)
                            .tag(country.code)
                    }
                } label: {
                    Label(NSLocalizedString("settings_holiday_country", comment: ""), systemImage: "calendar")
                }
                .pickerStyle(.menu)

                Text(NSLocalizedString("settings_holiday_description", comment: ""))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

#endif
