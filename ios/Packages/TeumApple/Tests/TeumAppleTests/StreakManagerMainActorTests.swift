@testable import TeumCore
@testable import TeumApple
import Foundation
import Testing

@MainActor
private final class MockNoteProvider: NoteProvider {
    var notes: [DayNote] = []
    func loadNotes() -> [DayNote] { notes }
    func loadAllNotes() -> [DayNote] { notes }
    func firstNoteDate(for _: Date) -> Date? { nil }
}

/// StreakManager is a thin view of TeumCore `Streak` over the notes: it recomputes on every note
/// change and stores nothing (the Streak rules themselves are tested in TeumCoreTests/StreakTests).
@MainActor
struct StreakManagerMainActorTests {
    static let grid = TimeGrid(timeZone: TimeZone(identifier: "Asia/Seoul")!, weekStart: .monday)

    static func day(_ text: String) -> Date {
        grid.date(of: CalendarDate(text: text)!).addingTimeInterval(12 * 3600)
    }

    @Test("Streak comes from the notes at start")
    func initialStreak() {
        let provider = MockNoteProvider()
        provider.notes = [DayNote(date: Self.day("2026-03-01"), text: "a"), DayNote(date: Self.day("2026-03-02"), text: "b")]
        let manager = StreakManager(noteProvider: provider, grid: { Self.grid }, now: { Self.day("2026-03-02") })
        #expect(manager.currentStreak == 2)
        #expect(manager.longestStreak == 2)
        #expect(manager.hasActivity(for: Self.day("2026-03-01")))
        #expect(!manager.hasActivity(for: Self.day("2026-02-28")))
    }

    @Test("A note change notification recomputes; deleting a day's note removes the day")
    func recomputesOnChange() {
        let provider = MockNoteProvider()
        let first = DayNote(date: Self.day("2026-03-01"), text: "a")
        provider.notes = [first, DayNote(date: Self.day("2026-03-02"), text: "b")]
        let manager = StreakManager(noteProvider: provider, grid: { Self.grid }, now: { Self.day("2026-03-02") })
        #expect(manager.currentStreak == 2)

        var deleted = first
        deleted.deletedAt = Date()
        provider.notes[0] = deleted
        NotificationCenter.default.post(name: .dayNoteDataChanged, object: nil)
        #expect(manager.currentStreak == 1)
        #expect(!manager.hasActivity(for: Self.day("2026-03-01")))
    }

    @Test("No notes, no streak")
    func empty() {
        let manager = StreakManager(noteProvider: MockNoteProvider(), grid: { Self.grid }, now: { Self.day("2026-03-02") })
        #expect(manager.currentStreak == 0)
        #expect(manager.streak.nextMilestone == 7)
    }
}
