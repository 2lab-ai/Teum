import TeumCore
import TeumApple
import SwiftUI

#if !EXTENSION
    struct NoteSearchView: View {
        @State private var showFilterOptions = false
        @State private var showExportOptions = false
        @State private var selectedFormat: NoteExporter.ExportFormat = .markdown
        @State private var includeStatistics = true
        @State private var exportInProgress = false
        @State private var searchManager: NoteSearchManager?

        @Environment(\.dismiss) private var dismiss
        @EnvironmentObject var languageManager: LanguageManager
        @EnvironmentObject var container: AppContainer
        @EnvironmentObject var dayNoteManager: DayNoteManager
        /// The search result the user tapped, opened in the editor.
        @State private var openedNote: DayNote?

        var body: some View {
            NavigationView {
                VStack(spacing: 0) {
                    // Search bar
                    searchBar

                    // Filter chips
                    if hasActiveFilters {
                        filterChips
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                    }

                    // Results or empty state
                    if searchManager?.isSearching == true {
                        ProgressView()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if searchManager?.searchResults.isEmpty == true, searchManager?.searchText.isEmpty == false {
                        emptySearchResults
                    } else {
                        searchResultsList
                    }
                }
                .navigationTitle(NSLocalizedString("search_notes", comment: ""))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button(NSLocalizedString("button_cancel", comment: "")) {
                            dismiss()
                        }
                    }

                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Button {
                                showFilterOptions = true
                            } label: {
                                Label(NSLocalizedString("search_filter_options", comment: ""), systemImage: "line.3.horizontal.decrease.circle")
                            }

                            Button {
                                showExportOptions = true
                            } label: {
                                Label(NSLocalizedString("export_button", comment: ""), systemImage: "square.and.arrow.up")
                            }
                            .disabled(searchManager?.searchResults.isEmpty != false && searchManager?.searchText.isEmpty != false)
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
                .sheet(item: $openedNote) { note in
                    DayNoteEditorView(note: note, date: note.date) { _ in
                        // Re-run the search: the list shows `searchResults`, not the reloaded notes.
                        searchManager?.refreshNotes()
                        searchManager?.performSearch()
                    }
                    .id(note.id)
                }
                .sheet(isPresented: $showFilterOptions) {
                    if let manager = searchManager {
                        FilterOptionsView(searchManager: manager)
                    }
                }
                .sheet(isPresented: $showExportOptions) {
                    ExportOptionsView(
                        notes: (searchManager?.searchResults.isEmpty == true && searchManager?.searchText.isEmpty == true)
                            ? (searchManager?.allNotes ?? []) : (searchManager?.searchResults ?? []),
                        selectedFormat: $selectedFormat,
                        includeStatistics: $includeStatistics,
                        exportInProgress: $exportInProgress,
                        exporter: container.noteExporter
                    )
                }
                .onAppear {
                    if searchManager == nil {
                        searchManager = NoteSearchManager(dayNoteManager: dayNoteManager)
                    }
                    searchManager?.refreshNotes()
                }
            }
        }

        private var searchBar: some View {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)

                TextField(NSLocalizedString("search_placeholder", comment: ""), text: Binding(
                    get: { searchManager?.searchText ?? "" },
                    set: { searchManager?.searchText = $0 }
                ))
                .textFieldStyle(.plain)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .onChange(of: searchManager?.searchText) { _, _ in
                    searchManager?.performSearch()
                }

                if searchManager?.searchText.isEmpty == false {
                    Button {
                        searchManager?.searchText = ""
                        searchManager?.performSearch()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Color(.systemGray6))
            .cornerRadius(10)
            .padding()
        }

        private var filterChips: some View {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    if searchManager?.dateRangeFilter != nil {
                        FilterChip(title: NSLocalizedString("search_date_range", comment: "")) {
                            searchManager?.dateRangeFilter = nil
                            searchManager?.performSearch()
                        }
                    }

                    if searchManager?.minCharacterCount != nil || searchManager?.maxCharacterCount != nil {
                        FilterChip(title: NSLocalizedString("search_character_count", comment: "")) {
                            searchManager?.minCharacterCount = nil
                            searchManager?.maxCharacterCount = nil
                            searchManager?.performSearch()
                        }
                    }

                    if (searchManager?.selectedWeekdays.count ?? 7) < 7 {
                        FilterChip(title: NSLocalizedString("search_weekdays", comment: "")) {
                            searchManager?.selectedWeekdays = Set(1 ... 7)
                            searchManager?.performSearch()
                        }
                    }

                    Button(NSLocalizedString("search_clear_all", comment: "")) {
                        searchManager?.clearSearch()
                    }
                    .font(.caption)
                    .foregroundColor(.primary)
                }
            }
        }

        private var searchResultsList: some View {
            ScrollView {
                LazyVStack(spacing: 12) {
                    // Show statistics at the top
                    if searchManager?.searchResults.isEmpty == false || searchManager?.searchText.isEmpty == true {
                        statisticsCard
                            .padding(.horizontal)
                            .padding(.top)
                    }

                    // Show search results
                    ForEach(resultsToShow) { note in
                        Button {
                            openedNote = note
                        } label: {
                            SearchResultCard(
                                note: note,
                                highlightedText: searchManager?.highlightedText(for: note) ?? AttributedString(note.text)
                            )
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal)
                    }
                }
                .padding(.bottom)
            }
        }

        private var resultsToShow: [DayNote] {
            if searchManager?.searchText.isEmpty == true, searchManager?.searchResults.isEmpty == true {
                return Array((searchManager?.allNotes ?? []).prefix(20))
            }
            return searchManager?.searchResults ?? []
        }

        private var emptySearchResults: some View {
            VStack(spacing: 16) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 48))
                    .foregroundColor(.secondary)

                Text(NSLocalizedString("search_no_results", comment: ""))
                    .font(.headline)

                Text(NSLocalizedString("search_adjust_filters", comment: ""))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }

        private var statisticsCard: some View {
            let stats = searchManager?.calculateStatistics() ?? NoteStatistics(
                totalNotes: 0,
                totalCharacters: 0,
                averageLength: 0,
                longestStreak: 0,
                mostProductiveWeekday: 0,
                weekdayDistribution: [:]
            )

            return VStack(alignment: .leading, spacing: 8) {
                Text(NSLocalizedString("search_statistics", comment: ""))
                    .font(.headline)

                HStack(spacing: 20) {
                    StatItem(label: NSLocalizedString("tab_notes", comment: ""), value: "\(stats.totalNotes)")
                    StatItem(label: NSLocalizedString("search_average_length", comment: ""), value: charsText(stats.averageLength))
                    StatItem(label: NSLocalizedString("streak_longest", comment: ""), value: String(
                        format: NSLocalizedString(stats.longestStreak == 1 ? "search_days_single" : "search_days_plural", comment: ""),
                        stats.longestStreak
                    ))
                }

                if stats.totalNotes > 0 {
                    Text(String(format: NSLocalizedString("search_most_productive", comment: ""), stats.weekdayName))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding()
            .background(Color(.systemGray6))
            .cornerRadius(12)
        }

        private var hasActiveFilters: Bool {
            searchManager?.dateRangeFilter != nil ||
                searchManager?.minCharacterCount != nil ||
                searchManager?.maxCharacterCount != nil ||
                (searchManager?.selectedWeekdays.count ?? 7) < 7
        }
    }

    private func charsText(_ count: Int) -> String {
        String(format: NSLocalizedString(count == 1 ? "search_chars_single" : "search_chars_plural", comment: ""), count)
    }

    struct FilterChip: View {
        let title: String
        let onRemove: () -> Void

        var body: some View {
            HStack(spacing: 4) {
                Text(title)
                    .font(.caption)

                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.12))
            .cornerRadius(15)
        }
    }

    struct StatItem: View {
        let label: String
        let value: String

        var body: some View {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(value)
                    .font(.subheadline)
                    .fontWeight(.medium)
            }
        }
    }

    struct SearchResultCard: View {
        let note: DayNote
        let highlightedText: AttributedString

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(note.date, format: Date.FormatStyle(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Spacer()

                    Text(charsText(note.charCount))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Text(highlightedText)
                    .font(.body)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }
            .padding()
            .background(Color(.systemBackground))
            .cornerRadius(12)
            .shadow(color: .black.opacity(0.05), radius: 2, x: 0, y: 1)
        }
    }

    #Preview {
        NoteSearchView()
            .environmentObject(LanguageManager())
    }
#endif
