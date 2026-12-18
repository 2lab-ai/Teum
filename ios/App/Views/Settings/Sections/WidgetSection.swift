//
//  WidgetSection.swift
//  App
//

import TeumApple
import TeumCore
import SwiftUI
import WidgetKit

#if !EXTENSION

    struct WidgetSection: View {
        @EnvironmentObject var languageManager: LanguageManager
        @Binding var sundayColorChoice: ColorChoice
        @Binding var ddayColorChoice: ColorChoice
        @Binding var showTodayTriangle: Bool
        @Binding var showDDayRing: Bool
        @Binding var showMonthIndicators: Bool
        @Binding var showWeekendSeparators: Bool
        @Binding var showFirstDayLabels: Bool
        @Binding var showSaturdaySeparator: Bool
        @Binding var showSundaySeparator: Bool
        @Binding var weekendSeparatorStyle: String
        @Binding var weekendSeparatorColorChoice: ColorChoice
        @Binding var weekStartsMonday: Bool

        var onSave: () -> Void

        var body: some View {
            Group {
                // Week Widget Settings
                Section(NSLocalizedString("settings_section_week_widget", comment: "")) {
                    Toggle(NSLocalizedString("settings_week_starts_monday", comment: ""), isOn: $weekStartsMonday)
                        .onChange(of: weekStartsMonday) {
                            saveWeekPreference()
                        }

                    Text(NSLocalizedString("settings_week_starts_description", comment: ""))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                // Full Year Widget Option
                Section(NSLocalizedString("settings_section_year_widget", comment: "")) {
                    Picker(NSLocalizedString("settings_sunday_color_option", comment: ""), selection: $sundayColorChoice) {
                        ForEach([ColorChoice.none, ColorChoice.gray, ColorChoice.paleRed]) { choice in
                            Text(choice.displayName()).tag(choice)
                        }
                    }
                    .pickerStyle(.automatic)
                    .onChange(of: sundayColorChoice) {
                        onSave()
                    }

                    Toggle(NSLocalizedString("settings_show_triangle_today", comment: ""), isOn: $showTodayTriangle)
                        .onChange(of: showTodayTriangle) {
                            onSave()
                        }

                    Toggle(NSLocalizedString("settings_overlay_dday_rings", comment: ""), isOn: $showDDayRing)
                        .onChange(of: showDDayRing) {
                            onSave()
                        }

                    Toggle(NSLocalizedString("settings_show_month_indicators", comment: ""), isOn: $showMonthIndicators)
                        .onChange(of: showMonthIndicators) {
                            onSave()
                        }

                    Toggle(NSLocalizedString("settings_show_weekend_separators", comment: ""), isOn: $showWeekendSeparators)
                        .onChange(of: showWeekendSeparators) {
                            onSave()
                        }

                    if showWeekendSeparators {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Toggle(
                                    NSLocalizedString("settings_saturday_left", comment: ""),
                                    isOn: $showSaturdaySeparator
                                )
                                .onChange(of: showSaturdaySeparator) {
                                    onSave()
                                }
                                Toggle(
                                    NSLocalizedString("settings_sunday_right", comment: ""),
                                    isOn: $showSundaySeparator
                                )
                                .onChange(of: showSundaySeparator) {
                                    onSave()
                                }
                            }

                            Picker(
                                NSLocalizedString("settings_line_style", comment: ""),
                                selection: $weekendSeparatorStyle
                            ) {
                                Text(NSLocalizedString("settings_line_solid", comment: "")).tag("solid")
                                Text(NSLocalizedString("settings_line_dotted", comment: "")).tag("dotted")
                            }
                            .pickerStyle(.segmented)
                            .onChange(of: weekendSeparatorStyle) {
                                onSave()
                            }

                            Picker(
                                NSLocalizedString("settings_separator_color", comment: ""),
                                selection: $weekendSeparatorColorChoice
                            ) {
                                ForEach([ColorChoice.gray, ColorChoice.paleRed]) { choice in
                                    Text(choice.displayName()).tag(choice)
                                }
                            }
                            .pickerStyle(.automatic)
                            .onChange(of: weekendSeparatorColorChoice) {
                                onSave()
                            }
                        }
                        .padding(.leading, 20)
                    }

                    Toggle(NSLocalizedString("settings_show_first_day_labels", comment: ""), isOn: $showFirstDayLabels)
                        .onChange(of: showFirstDayLabels) {
                            onSave()
                        }
                }
            }
            .id(languageManager.currentLanguage)
        }

        private func saveWeekPreference() {
            let defaults = UserDefaults.appGroup!
            defaults.set(weekStartsMonday, forKey: SharedSettingsKey.weekStartsMonday)
            defaults.synchronize()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

#endif
