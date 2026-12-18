import TeumApple
import TeumCore
import Foundation

/// Manages search and filtering functionality for DayNotes
@MainActor
class NoteSearchManager: ObservableObject {
    @Published var searchText: String = ""
    @Published var searchResults: [DayNote] = []
    @Published var isSearching: Bool = false

    // Filter options
    @Published var dateRangeFilter: DateRange?
    @Published var minCharacterCount: Int?
    @Published var maxCharacterCount: Int?
    @Published var selectedWeekdays: Set<Int> = Set(1 ... 7) // 1 = Sunday, 7 = Saturday

    private let dayNoteManager: DayNoteManager
    private let searchService = NoteSearchService()
    private(set) var allNotes: [DayNote] = []

    init(dayNoteManager: DayNoteManager) {
        self.dayNoteManager = dayNoteManager
        refreshNotes()
    }

    /// Refresh the cached notes from DayNoteManager
    func refreshNotes() {
        allNotes = dayNoteManager.loadNotes()
            .filter(\.isVisible)
            .sorted { firstNote, secondNote in firstNote.date > secondNote.date } // Most recent first
    }

    /// Perform search with current filters
    func performSearch() {
        isSearching = true

        // Bridge app-level DateRange to package DateRangeFilter
        let mappedRange: DateRangeFilter? = dateRangeFilter.map { range in .init(start: range.start, end: range.end) }
        searchResults = searchService.filter(
            notes: allNotes,
            query: searchText.isEmpty ? nil : searchText,
            dateRange: mappedRange,
            minCharacters: minCharacterCount,
            maxCharacters: maxCharacterCount,
            weekdays: selectedWeekdays
        )
        isSearching = false
    }

    /// Clear all filters and search
    func clearSearch() {
        searchText = ""
        dateRangeFilter = nil
        minCharacterCount = nil
        maxCharacterCount = nil
        selectedWeekdays = Set(1 ... 7)
        searchResults = []
    }

    /// Get highlighted text for search result
    func highlightedText(for note: DayNote) -> AttributedString {
        guard !searchText.isEmpty else {
            return AttributedString(note.text)
        }

        var attributedString = AttributedString(note.text)
        let searchLower = searchText.lowercased()
        let textLower = note.text.lowercased()

        var searchStartIndex = textLower.startIndex

        while let range = textLower.range(of: searchLower, range: searchStartIndex ..< textLower.endIndex) {
            let nsRange = NSRange(range, in: note.text)
            if let attributedRange = Range(nsRange, in: attributedString) {
                attributedString[attributedRange].backgroundColor = .yellow.opacity(0.3)
                attributedString[attributedRange].foregroundColor = .primary
            }
            searchStartIndex = range.upperBound
        }

        return attributedString
    }

    /// Calculate statistics for the current search results
    func calculateStatistics() -> NoteStatistics {
        let notes = searchResults.isEmpty && searchText.isEmpty ? allNotes : searchResults
        let statistics = searchService.statistics(for: notes)
        return NoteStatistics(
            totalNotes: statistics.totalNotes,
            totalCharacters: statistics.totalCharacters,
            averageLength: statistics.averageLength,
            longestStreak: statistics.longestStreak,
            mostProductiveWeekday: statistics.mostProductiveWeekday,
            weekdayDistribution: statistics.weekdayDistribution
        )
    }
}

/// Date range for filtering retained for UI; logic bridges to package `DateRangeFilter`.
struct DateRange { let start: Date; let end: Date }

/// App-facing statistics wrapper computed from `NoteSearchStatistics`.
struct NoteStatistics {
    let totalNotes: Int
    let totalCharacters: Int
    let averageLength: Int
    let longestStreak: Int
    let mostProductiveWeekday: Int
    let weekdayDistribution: [Int: Int]

    var weekdayName: String {
        let formatter = DateFormatter()
        // Get app language from UserDefaults if available
        if let appLanguage = UserDefaults.standard.string(forKey: "AppLanguage") {
            formatter.locale = Locale(identifier: appLanguage)
        } else {
            formatter.locale = Locale.current
        }
        let weekdaySymbols = formatter.weekdaySymbols ?? []
        guard mostProductiveWeekday > 0, mostProductiveWeekday <= weekdaySymbols.count else { return "" }
        return weekdaySymbols[mostProductiveWeekday - 1]
    }
}
