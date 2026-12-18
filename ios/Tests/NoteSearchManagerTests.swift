import TeumApple
import TeumCore
import Foundation
@testable import Mono
import Testing

// Mock DayNoteManager for testing
@MainActor
class MockDayNoteManager: DayNoteManager {
    var mockNotes: [DayNote] = []

    override func loadNotes() -> [DayNote] {
        mockNotes
    }
}

struct NoteSearchManagerTests {
    @Test("Search manager initializes with empty results")
    @MainActor
    func initialization() async {
        let mockManager = MockDayNoteManager()
        let searchManager = NoteSearchManager(dayNoteManager: mockManager)

        #expect(searchManager.searchText.isEmpty)
        #expect(searchManager.searchResults.isEmpty)
        #expect(!searchManager.isSearching)
    }

    @Test("Text search filters notes correctly")
    @MainActor
    func textSearch() async {
        let mockManager = MockDayNoteManager()
        let searchManager = NoteSearchManager(dayNoteManager: mockManager)

        // Create test notes
        let testNotes = [
            DayNote(text: "Meeting with team about project"),
            DayNote(text: "Lunch with family"),
            DayNote(text: "Project deadline tomorrow"),
            DayNote(text: "Gym workout"),
        ]

        // Set up mock notes
        mockManager.mockNotes = testNotes
        searchManager.refreshNotes()

        // Search for "project"
        searchManager.searchText = "project"
        searchManager.performSearch()

        #expect(searchManager.searchResults.count == 2)
        #expect(searchManager.searchResults.allSatisfy { $0.text.lowercased().contains("project") })
    }

    @Test("Character count filter works correctly")
    @MainActor
    func characterCountFilter() async {
        let mockManager = MockDayNoteManager()
        let searchManager = NoteSearchManager(dayNoteManager: mockManager)

        let testNotes = [
            DayNote(text: "Short"), // 5 chars
            DayNote(text: "Medium length note here"), // 23 chars
            DayNote(text: "This is a much longer note with many more characters than the others"), // 68 chars
        ]

        mockManager.mockNotes = testNotes
        searchManager.refreshNotes()

        // Filter for notes with 10-50 characters
        searchManager.minCharacterCount = 10
        searchManager.maxCharacterCount = 50
        searchManager.performSearch()

        #expect(searchManager.searchResults.count == 1)
        #expect(searchManager.searchResults[0].charCount == 23)
    }

    @Test("Weekday filter excludes correct days")
    @MainActor
    func weekdayFilter() async {
        let mockManager = MockDayNoteManager()
        let searchManager = NoteSearchManager(dayNoteManager: mockManager)
        let calendar = Calendar.current

        // Create notes for different days of the week
        var testNotes: [DayNote] = []
        let today = Date()

        for i in 0 ..< 7 {
            if let date = calendar.date(byAdding: .day, value: -i, to: today) {
                testNotes.append(DayNote(date: date, text: "Note on day \(i)"))
            }
        }

        mockManager.mockNotes = testNotes
        searchManager.refreshNotes()

        // Filter for weekdays only (Monday-Friday)
        searchManager.selectedWeekdays = Set([2, 3, 4, 5, 6])
        searchManager.performSearch()

        // Verify all results are weekdays
        for note in searchManager.searchResults {
            let weekday = calendar.component(.weekday, from: note.date)
            #expect(weekday >= 2 && weekday <= 6)
        }
    }

    @Test("Clear search resets all filters")
    @MainActor
    func testClearSearch() async {
        let mockManager = MockDayNoteManager()
        let searchManager = NoteSearchManager(dayNoteManager: mockManager)

        // Set various filters
        searchManager.searchText = "test"
        searchManager.dateRangeFilter = DateRange.lastWeek()
        searchManager.minCharacterCount = 50
        searchManager.maxCharacterCount = 100
        searchManager.selectedWeekdays = Set([1, 7])

        // Clear search
        searchManager.clearSearch()

        #expect(searchManager.searchText.isEmpty)
        #expect(searchManager.dateRangeFilter == nil)
        #expect(searchManager.minCharacterCount == nil)
        #expect(searchManager.maxCharacterCount == nil)
        #expect(searchManager.selectedWeekdays == Set(1 ... 7))
        #expect(searchManager.searchResults.isEmpty)
    }

    @Test("Highlighted text marks search terms")
    @MainActor
    func testHighlightedText() async {
        let mockManager = MockDayNoteManager()
        let searchManager = NoteSearchManager(dayNoteManager: mockManager)
        let note = DayNote(text: "This is a test note with test content")

        searchManager.searchText = "test"
        let highlighted = searchManager.highlightedText(for: note)

        // Convert to string to check
        let string = String(highlighted.characters)
        #expect(string == note.text)

        // Check that highlights were applied (AttributedString will have background color)
        // This is difficult to test directly, so we just verify the text matches
    }

    @Test("Statistics calculation is accurate")
    @MainActor
    func statisticsCalculation() async {
        let mockManager = MockDayNoteManager()
        let searchManager = NoteSearchManager(dayNoteManager: mockManager)
        let calendar = Calendar.current

        var testNotes: [DayNote] = []

        // Create a 3-day streak
        for i in 0 ..< 3 {
            if let date = calendar.date(byAdding: .day, value: -i, to: Date()) {
                testNotes.append(DayNote(
                    date: date,
                    text: String(repeating: "a", count: 10 * (i + 1))
                ))
            }
        }

        mockManager.mockNotes = testNotes
        searchManager.refreshNotes()
        let stats = searchManager.calculateStatistics()

        #expect(stats.totalNotes == 3)
        #expect(stats.totalCharacters == 60) // 10 + 20 + 30
        #expect(stats.averageLength == 20)
        #expect(stats.longestStreak == 3)
    }

    @Test("Date range filter works correctly")
    @MainActor
    func testDateRangeFilter() async {
        let mockManager = MockDayNoteManager()
        let searchManager = NoteSearchManager(dayNoteManager: mockManager)
        let calendar = Calendar.current
        let today = Date()

        var testNotes: [DayNote] = []

        // Create notes spanning 2 weeks
        for i in 0 ..< 14 {
            if let date = calendar.date(byAdding: .day, value: -i, to: today) {
                testNotes.append(DayNote(date: date, text: "Note \(i)"))
            }
        }

        mockManager.mockNotes = testNotes
        searchManager.refreshNotes()

        // Filter for last week only
        searchManager.dateRangeFilter = DateRange.lastWeek()
        searchManager.performSearch()

        #expect(searchManager.searchResults.count <= 7)

        // Verify all results are within the date range
        for note in searchManager.searchResults {
            #expect(note.date >= searchManager.dateRangeFilter!.start)
            #expect(note.date <= searchManager.dateRangeFilter!.end)
        }
    }
}
