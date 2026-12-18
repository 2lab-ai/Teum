@testable import TeumCore
@testable import TeumApple
import XCTest

final class NoteSearchServiceTests: XCTestCase {
    let service = NoteSearchService()

    func makeNotes() -> [DayNote] {
        let cal = Calendar.current
        let base = cal.startOfDay(for: Date())
        return [
            DayNote(date: base, text: "Hello World"),
            DayNote(date: cal.date(byAdding: .day, value: -1, to: base)!, text: "Swift Testing"),
            DayNote(date: cal.date(byAdding: .day, value: -2, to: base)!, text: "Another day another note"),
            DayNote(date: cal.date(byAdding: .day, value: -10, to: base)!, text: "edge"),
        ]
    }

    func testTextSearchFiltersResults() {
        let notes = makeNotes()
        let filtered = service.filter(notes: notes, query: "swift")
        XCTAssertEqual(filtered.count, 1)
        XCTAssertTrue(filtered[0].text.lowercased().contains("swift"))
    }

    func testDateRangeFilters() {
        let cal = Calendar.current
        let base = cal.startOfDay(for: Date())
        let notes = makeNotes()
        let range = DateRangeFilter(start: cal.date(byAdding: .day, value: -2, to: base)!, end: base)
        let filtered = service.filter(notes: notes, dateRange: range)
        XCTAssertEqual(filtered.count, 3)
    }

    func testCharacterCountFilters() {
        let notes = makeNotes()
        let minFiltered = service.filter(notes: notes, minCharacters: 12)
        XCTAssertTrue(minFiltered.allSatisfy { $0.charCount >= 12 })

        let maxFiltered = service.filter(notes: notes, maxCharacters: 5)
        XCTAssertEqual(maxFiltered.count, 1)
        XCTAssertEqual(maxFiltered.first?.text, "edge")
    }

    func testWeekdayFilter() {
        let notes = makeNotes()
        let cal = Calendar.current
        let weekdays = Set(notes.map { cal.component(.weekday, from: $0.date) })
        // Pick a weekday not present (if possible)
        let notPresent = Set(1 ... 7).subtracting(weekdays)
        if let only = notPresent.first {
            let filtered = service.filter(notes: notes, weekdays: [only])
            XCTAssertEqual(filtered.count, 0)
        }
        // Allow only the weekday of the first note
        let weekday = cal.component(.weekday, from: notes[0].date)
        let filtered2 = service.filter(notes: notes, weekdays: [weekday])
        XCTAssertTrue(filtered2.allSatisfy { cal.component(.weekday, from: $0.date) == weekday })
    }

    func testStatistics() {
        let notes = makeNotes()
        let stats = service.statistics(for: notes)
        XCTAssertEqual(stats.totalNotes, notes.count)
        XCTAssertEqual(stats.totalCharacters, notes.reduce(0) { $0 + $1.charCount })
        XCTAssertGreaterThanOrEqual(stats.longestStreak, 1)
        XCTAssertTrue((1 ... 7).contains(stats.mostProductiveWeekday))
    }
}
