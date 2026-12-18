@testable import TeumCore
@testable import TeumApple
import Foundation
import Testing

/// Tests for MockNoteProvider functionality
/// Verifies that the mock provider correctly implements the NoteProvider protocol
@Suite("MockNoteProvider Tests")
struct MockNoteProviderTests {
    /// Helper to create a mock provider with test data
    @MainActor
    private func createProvider(with notes: [DayNote] = []) -> MockNoteProvider {
        let provider = MockNoteProvider()
        provider.notes = notes
        return provider
    }

    // MARK: - Basic Loading Tests

    @Test("loadNotes returns all notes")
    @MainActor
    func loadNotesReturnsAll() async throws {
        // Arrange
        let note1 = DayNote(date: Date(), text: "First note")
        let note2 = DayNote(date: Date().addingTimeInterval(-86400), text: "Second note")
        let note3 = DayNote(date: Date().addingTimeInterval(-172_800), text: "Third note")

        let provider = createProvider(with: [note1, note2, note3])

        // Act
        let loadedNotes = provider.loadNotes()

        // Assert
        #expect(loadedNotes.count == 3)
        #expect(loadedNotes.contains { $0.id == note1.id })
        #expect(loadedNotes.contains { $0.id == note2.id })
        #expect(loadedNotes.contains { $0.id == note3.id })
    }

    @Test("loadAllNotes returns same as loadNotes")
    @MainActor
    func loadAllNotesConsistency() async throws {
        // Arrange
        let notes = (0 ..< 5).map { index in
            DayNote(
                date: Date().addingTimeInterval(Double(-index * 86400)),
                text: "Note \(index)"
            )
        }
        let provider = createProvider(with: notes)

        // Act
        let loadedNotes = provider.loadNotes()
        let allNotes = provider.loadAllNotes()

        // Assert
        #expect(loadedNotes.count == allNotes.count)
        #expect(Set(loadedNotes.map(\.id)) == Set(allNotes.map(\.id)))
    }

    @Test("empty provider returns empty arrays")
    @MainActor
    func emptyProvider() async throws {
        // Arrange
        let provider = createProvider()

        // Act
        let loadedNotes = provider.loadNotes()
        let allNotes = provider.loadAllNotes()
        let todayNotes = provider.notes(for: Date())

        // Assert
        #expect(loadedNotes.isEmpty)
        #expect(allNotes.isEmpty)
        #expect(todayNotes.isEmpty)
    }

    // MARK: - Date Filtering Tests

    @Test("notes(for:) filters by specific date")
    @MainActor
    func notesForDateFiltering() async throws {
        // Arrange
        let calendar = Calendar.current
        // Use noon as base time to avoid day boundary issues
        let todayNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        let yesterday = calendar.date(byAdding: .day, value: -1, to: todayNoon)!
        let twoDaysAgo = calendar.date(byAdding: .day, value: -2, to: todayNoon)!

        let todayNotes = [
            DayNote(date: todayNoon, text: "Today morning"),
            DayNote(date: todayNoon.addingTimeInterval(3600), text: "Today afternoon"), // 1 PM - safely within same day
        ]
        let yesterdayNote = DayNote(date: yesterday, text: "Yesterday's note")
        let oldNote = DayNote(date: twoDaysAgo, text: "Old note")

        let allNotes = todayNotes + [yesterdayNote, oldNote]
        let provider = createProvider(with: allNotes)

        // Act
        let fetchedTodayNotes = provider.notes(for: todayNoon)
        let fetchedYesterdayNotes = provider.notes(for: yesterday)
        let fetchedOldNotes = provider.notes(for: twoDaysAgo)

        // Assert
        #expect(fetchedTodayNotes.count == 2)
        #expect(fetchedTodayNotes.allSatisfy { note in
            todayNotes.contains { $0.id == note.id }
        })

        #expect(fetchedYesterdayNotes.count == 1)
        #expect(fetchedYesterdayNotes.first?.id == yesterdayNote.id)

        #expect(fetchedOldNotes.count == 1)
        #expect(fetchedOldNotes.first?.id == oldNote.id)
    }

    @Test("notes(for:) handles same day different times")
    @MainActor
    func notesForSameDayDifferentTimes() async throws {
        // Arrange
        let calendar = Calendar.current
        let baseDate = calendar.startOfDay(for: Date())

        let morningNote = DayNote(
            date: baseDate.addingTimeInterval(8 * 3600), // 8 AM
            text: "Morning note"
        )
        let afternoonNote = DayNote(
            date: baseDate.addingTimeInterval(14 * 3600), // 2 PM
            text: "Afternoon note"
        )
        let eveningNote = DayNote(
            date: baseDate.addingTimeInterval(20 * 3600), // 8 PM
            text: "Evening note"
        )

        let provider = createProvider(with: [morningNote, afternoonNote, eveningNote])

        // Act - query with noon time
        let queryDate = baseDate.addingTimeInterval(12 * 3600)
        let notesForDay = provider.notes(for: queryDate)

        // Assert
        #expect(notesForDay.count == 3)
        #expect(notesForDay.contains { $0.id == morningNote.id })
        #expect(notesForDay.contains { $0.id == afternoonNote.id })
        #expect(notesForDay.contains { $0.id == eveningNote.id })
    }

    @Test("notes(for:) returns empty for future dates")
    @MainActor
    func notesForFutureDate() async throws {
        // Arrange
        let today = Date()
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today)!
        let nextWeek = Calendar.current.date(byAdding: .weekOfYear, value: 1, to: today)!

        let todayNote = DayNote(date: today, text: "Today's note")
        let provider = createProvider(with: [todayNote])

        // Act
        let tomorrowNotes = provider.notes(for: tomorrow)
        let nextWeekNotes = provider.notes(for: nextWeek)

        // Assert
        #expect(tomorrowNotes.isEmpty)
        #expect(nextWeekNotes.isEmpty)
    }

    // MARK: - First Note Date Tests

    @Test("firstNoteDate returns earliest note for date")
    @MainActor
    func firstNoteDateReturnsEarliest() async throws {
        // Arrange
        let baseDate = Calendar.current.startOfDay(for: Date())
        let firstNote = DayNote(
            date: baseDate.addingTimeInterval(3600), // 1 AM
            text: "First"
        )
        let secondNote = DayNote(
            date: baseDate.addingTimeInterval(7200), // 2 AM
            text: "Second"
        )
        let thirdNote = DayNote(
            date: baseDate.addingTimeInterval(10800), // 3 AM
            text: "Third"
        )

        // Shuffle to ensure order independence
        let provider = createProvider(with: [thirdNote, firstNote, secondNote])

        // Act
        let firstDate = provider.firstNoteDate(for: baseDate)

        // Assert
        #expect(firstDate == firstNote.date)
    }

    @Test("firstNoteDate returns nil for date with no notes")
    @MainActor
    func firstNoteDateReturnsNilWhenNoNotes() async throws {
        // Arrange
        let today = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today)!

        let todayNote = DayNote(date: today, text: "Today's note")
        let provider = createProvider(with: [todayNote])

        // Act
        let yesterdayFirstDate = provider.firstNoteDate(for: yesterday)

        // Assert
        #expect(yesterdayFirstDate == nil)
    }

    // MARK: - shouldReturnNotes Flag Tests

    @Test("shouldReturnNotes controls notes(for:) behavior")
    @MainActor
    func shouldReturnNotesFlag() async throws {
        // Arrange
        let today = Date()
        let note = DayNote(date: today, text: "Test note")
        let provider = createProvider(with: [note])

        // Act & Assert - Flag enabled (default)
        provider.shouldReturnNotes = true
        let notesWhenEnabled = provider.notes(for: today)
        #expect(notesWhenEnabled.count == 1)
        #expect(notesWhenEnabled.first?.id == note.id)

        // Act & Assert - Flag disabled
        provider.shouldReturnNotes = false
        let notesWhenDisabled = provider.notes(for: today)
        #expect(notesWhenDisabled.isEmpty)

        // Verify loadNotes still works
        let loadedNotes = provider.loadNotes()
        #expect(loadedNotes.count == 1)

        // Verify loadAllNotes still works
        let allNotes = provider.loadAllNotes()
        #expect(allNotes.count == 1)
    }

    @Test("shouldReturnNotes affects firstNoteDate")
    @MainActor
    func shouldReturnNotesAffectsFirstNoteDate() async throws {
        // Arrange
        let today = Date()
        let note = DayNote(date: today, text: "Test note")
        let provider = createProvider(with: [note])

        // Act & Assert - Flag enabled
        provider.shouldReturnNotes = true
        let firstDateWhenEnabled = provider.firstNoteDate(for: today)
        #expect(firstDateWhenEnabled == note.date)

        // Act & Assert - Flag disabled
        provider.shouldReturnNotes = false
        let firstDateWhenDisabled = provider.firstNoteDate(for: today)
        #expect(firstDateWhenDisabled == nil)
    }

    // MARK: - Integration Tests

    @Test("provider handles large datasets efficiently")
    @MainActor
    func largeDatasetHandling() async throws {
        // Arrange - Create 1000 notes across 100 days
        let notes = (0 ..< 1000).map { index in
            let dayOffset = index / 10 // 10 notes per day
            let hourOffset = (index % 10) * 2 // Spread across day
            let date = Date()
                .addingTimeInterval(Double(-dayOffset * 86400))
                .addingTimeInterval(Double(hourOffset * 3600))

            return DayNote(
                date: date,
                text: "Note \(index) for day \(dayOffset)"
            )
        }

        let provider = createProvider(with: notes)

        // Act
        let allNotes = provider.loadAllNotes()
        let todayNotes = provider.notes(for: Date())
        let firstDate = provider.firstNoteDate(for: Date())

        // Assert
        #expect(allNotes.count == 1000)
        #expect(todayNotes.count == 10) // Should have 10 notes for today
        #expect(firstDate != nil)
    }

    @Test("provider maintains note order consistency")
    @MainActor
    func noteOrderConsistency() async throws {
        // Arrange
        let notes = (0 ..< 10).map { index in
            DayNote(
                date: Date().addingTimeInterval(Double(-index * 3600)),
                text: "Note \(index)"
            )
        }
        let provider = createProvider(with: notes)

        // Act - Load notes multiple times
        let load1 = provider.loadNotes()
        let load2 = provider.loadNotes()
        let load3 = provider.loadAllNotes()

        // Assert - Order should be consistent
        #expect(load1.map(\.id) == load2.map(\.id))
        #expect(load2.map(\.id) == load3.map(\.id))
    }
}

// MARK: - Helper MockNoteProvider

/// Mock implementation of NoteProvider for testing
@MainActor
private class MockNoteProvider: NoteProvider {
    var notes: [DayNote] = []
    var shouldReturnNotes = true

    func notes(for date: Date) -> [DayNote] {
        guard shouldReturnNotes else { return [] }
        return notes.filter { Calendar.current.isDate($0.date, inSameDayAs: date) }
    }

    func firstNoteDate(for date: Date) -> Date? {
        notes(for: date).min(by: { $0.date < $1.date })?.date
    }

    func loadAllNotes() -> [DayNote] {
        notes
    }

    func loadNotes() -> [DayNote] {
        notes
    }
}
