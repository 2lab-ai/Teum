import Foundation
@testable import TeumCore
import Testing

@Suite("Streak from notes")
struct StreakTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul")!
    static let grid = TimeGrid(timeZone: seoul, weekStart: .monday)

    static func at(_ day: String, _ hour: Int = 12) -> Date {
        let d = CalendarDate(text: day)!
        return grid.date(of: d).addingTimeInterval(Double(hour) * 3600)
    }

    static func notes(_ days: [String], deleted: [String] = [], empty: [String] = []) -> [DayNote] {
        days.map { DayNote(date: at($0), text: "x") }
            + deleted.map { DayNote(date: at($0), text: "x", deletedAt: Date()) }
            + empty.map { DayNote(date: at($0), text: "   ") }
    }

    @Test("Run ending today counts")
    func endingToday() {
        let s = Streak(notes: Self.notes(["2026-03-01", "2026-03-02", "2026-03-03"]), today: Self.at("2026-03-03", 20), grid: Self.grid)
        #expect(s.currentStreak == 3)
        #expect(s.longestStreak == 3)
    }

    @Test("Today without a note yet keeps yesterday's run")
    func todayStillOpen() {
        let s = Streak(notes: Self.notes(["2026-03-01", "2026-03-02"]), today: Self.at("2026-03-03", 8), grid: Self.grid)
        #expect(s.currentStreak == 2)
    }

    @Test("A missed day resets to 0, the longest run stays")
    func missedDay() {
        let s = Streak(notes: Self.notes(["2026-02-27", "2026-02-28", "2026-03-01", "2026-03-03"]), today: Self.at("2026-03-05"), grid: Self.grid)
        #expect(s.currentStreak == 0)
        #expect(s.longestStreak == 3)
    }

    @Test("Notes in the trash and whitespace-only notes do not count")
    func onlyVisibleNotes() {
        let s = Streak(notes: Self.notes(["2026-03-01"], deleted: ["2026-03-02"], empty: ["2026-03-03"]), today: Self.at("2026-03-03"), grid: Self.grid)
        #expect(s.currentStreak == 0)
        #expect(s.activeDays == [CalendarDate(year: 2026, month: 3, day: 1)!])
    }

    @Test("Days are TimeGrid days: 23:30 and 00:30 are two days in Seoul")
    func dayBoundary() {
        let notes = [DayNote(date: Self.at("2026-03-01", 23).addingTimeInterval(1800), text: "a"),
                     DayNote(date: Self.at("2026-03-02", 0).addingTimeInterval(1800), text: "b")]
        #expect(Streak(notes: notes, today: Self.at("2026-03-02"), grid: Self.grid).currentStreak == 2)
    }

    @Test("Several notes on one day count once; leap day joins the run")
    func leapDay() {
        let s = Streak(notes: Self.notes(["2028-02-28", "2028-02-29", "2028-02-29", "2028-03-01"]), today: Self.at("2028-03-01"), grid: Self.grid)
        #expect(s.currentStreak == 3)
    }

    @Test("Milestones: reached days and the next goal")
    func milestones() {
        let days = (0 ..< 8).map { Self.grid.adding(days: $0, to: CalendarDate(year: 2026, month: 1, day: 1)!).text }
        let s = Streak(notes: Self.notes(days), today: Self.at("2026-01-08"), grid: Self.grid)
        #expect(s.currentStreak == 8)
        #expect(s.milestones == [7: CalendarDate(year: 2026, month: 1, day: 7)!])
        #expect(s.nextMilestone == 30)
        #expect(Streak.milestoneTitle(for: 7) == "Week Warrior")
        #expect(Streak(notes: [], today: Date(), grid: Self.grid).currentStreak == 0)
    }
}
