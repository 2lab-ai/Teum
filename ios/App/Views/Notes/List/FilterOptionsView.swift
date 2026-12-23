import TeumApple
import SwiftUI

#if !EXTENSION
    struct FilterOptionsView: View {
        @ObservedObject var searchManager: NoteSearchManager
        @EnvironmentObject private var languageManager: LanguageManager
        @Environment(\.dismiss) private var dismiss

        @State private var selectedStartDate = Date()
        @State private var selectedEndDate = Date()
        @State private var useDateRange = false
        @State private var useCharacterRange = false
        @State private var minCharacters = ""
        @State private var maxCharacters = ""

        /// 1 = Sunday, 7 = Saturday.
        private var weekdays: [(Int, String)] { Array(zip(1 ... 7, languageManager.weekdaySymbols)) }

        var body: some View {
            NavigationView {
                Form {
                    // Date Range Section
                    Section {
                        Toggle(NSLocalizedString("search_filter_by_date", comment: ""), isOn: $useDateRange)

                        if useDateRange {
                            DatePicker(NSLocalizedString("search_start_date", comment: ""), selection: $selectedStartDate, displayedComponents: .date)
                            DatePicker(NSLocalizedString("search_end_date", comment: ""), selection: $selectedEndDate, displayedComponents: .date)

                            HStack {
                                Button(NSLocalizedString("last_week", comment: "")) {
                                    let range = DateRange.lastWeek()
                                    selectedStartDate = range.start
                                    selectedEndDate = range.end
                                }
                                .buttonStyle(.bordered)

                                Button(NSLocalizedString("last_month", comment: "")) {
                                    let range = DateRange.lastMonth()
                                    selectedStartDate = range.start
                                    selectedEndDate = range.end
                                }
                                .buttonStyle(.bordered)

                                Button(NSLocalizedString("last_year", comment: "")) {
                                    let range = DateRange.lastYear()
                                    selectedStartDate = range.start
                                    selectedEndDate = range.end
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    } header: {
                        Text(NSLocalizedString("search_date_range", comment: ""))
                    }

                    // Character Count Section
                    Section {
                        Toggle(NSLocalizedString("search_filter_by_length", comment: ""), isOn: $useCharacterRange)

                        if useCharacterRange {
                            HStack {
                                Text(NSLocalizedString("search_min", comment: ""))
                                TextField("0", text: $minCharacters)
                                    .keyboardType(.numberPad)
                                    .textFieldStyle(.roundedBorder)
                            }

                            HStack {
                                Text(NSLocalizedString("search_max", comment: ""))
                                TextField("1000", text: $maxCharacters)
                                    .keyboardType(.numberPad)
                                    .textFieldStyle(.roundedBorder)
                            }

                            HStack {
                                Button(NSLocalizedString("short_less_50", comment: "")) {
                                    minCharacters = ""
                                    maxCharacters = "50"
                                }
                                .buttonStyle(.bordered)

                                Button(NSLocalizedString("medium_50_150", comment: "")) {
                                    minCharacters = "50"
                                    maxCharacters = "150"
                                }
                                .buttonStyle(.bordered)

                                Button(NSLocalizedString("long_more_150", comment: "")) {
                                    minCharacters = "150"
                                    maxCharacters = ""
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    } header: {
                        Text(NSLocalizedString("search_character_count", comment: ""))
                    }

                    // Weekday Section
                    Section {
                        ForEach(weekdays, id: \.0) { weekday in
                            HStack {
                                Text(weekday.1)
                                Spacer()
                                if searchManager.selectedWeekdays.contains(weekday.0) {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(.accentColor)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if searchManager.selectedWeekdays.contains(weekday.0) {
                                    searchManager.selectedWeekdays.remove(weekday.0)
                                } else {
                                    searchManager.selectedWeekdays.insert(weekday.0)
                                }
                            }
                        }

                        HStack {
                            Button(NSLocalizedString("clear_all", comment: "")) {
                                searchManager.selectedWeekdays.removeAll()
                            }
                            .buttonStyle(.bordered)

                            Button(NSLocalizedString("select_all", comment: "")) {
                                searchManager.selectedWeekdays = Set(weekdays.map(\.0))
                            }
                            .buttonStyle(.bordered)
                        }
                    } header: {
                        Text(NSLocalizedString("search_weekdays", comment: ""))
                    }
                }
                .navigationTitle(NSLocalizedString("notes_filter_options", comment: ""))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(NSLocalizedString("apply", comment: "")) {
                            if useDateRange {
                                searchManager.dateRangeFilter = DateRange(start: selectedStartDate, end: selectedEndDate)
                            } else {
                                searchManager.dateRangeFilter = nil
                            }

                            if useCharacterRange {
                                let min = Int(minCharacters) ?? 0
                                let max = Int(maxCharacters)
                                searchManager.minCharacterCount = min > 0 ? min : nil
                                searchManager.maxCharacterCount = max
                            } else {
                                searchManager.minCharacterCount = nil
                                searchManager.maxCharacterCount = nil
                            }

                            searchManager.performSearch()
                            dismiss()
                        }
                    }

                    ToolbarItem(placement: .cancellationAction) {
                        Button(NSLocalizedString("button_cancel", comment: "")) {
                            dismiss()
                        }
                    }
                }
            }
            .onAppear {
                // Restore current filter settings
                if let dateRange = searchManager.dateRangeFilter {
                    useDateRange = true
                    selectedStartDate = dateRange.start
                    selectedEndDate = dateRange.end
                }

                if searchManager.minCharacterCount != nil || searchManager.maxCharacterCount != nil {
                    useCharacterRange = true
                    minCharacters = searchManager.minCharacterCount.map { String($0) } ?? ""
                    maxCharacters = searchManager.maxCharacterCount.map { String($0) } ?? ""
                }
            }
        }
    }

    // DateRange is now defined in NoteSearchManager.swift to avoid duplication
    extension DateRange {
        static func lastWeek() -> DateRange {
            let end = Date()
            let start = Calendar.current.date(byAdding: .day, value: -7, to: end) ?? end
            return DateRange(start: start, end: end)
        }

        static func lastMonth() -> DateRange {
            let end = Date()
            let start = Calendar.current.date(byAdding: .month, value: -1, to: end) ?? end
            return DateRange(start: start, end: end)
        }

        static func lastYear() -> DateRange {
            let end = Date()
            let start = Calendar.current.date(byAdding: .year, value: -1, to: end) ?? end
            return DateRange(start: start, end: end)
        }
    }
#endif
