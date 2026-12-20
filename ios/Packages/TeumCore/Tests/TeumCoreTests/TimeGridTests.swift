import Foundation
@testable import TeumCore
import Testing

/// Promise 1 of `.prd/01-spec.md` §2: a day is 96 quarter-hour slots, a week 7 days, a year 365
/// (leap year 366) days — the same on every device, whatever its calendar or first weekday.
@Suite("Time grid")
struct TimeGridTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul")!
    static let newYork = TimeZone(identifier: "America/New_York")!

    /// A wall-clock time in `zone`, built without any device calendar.
    static func at(_ text: String, _ zone: TimeZone) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        let p = text.split(whereSeparator: { "- :".contains($0) }).map { Int($0)! }
        return c.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: p[3], minute: p[4], second: p.count > 5 ? p[5] : 0))!
    }

    // MARK: A3

    @Test("A3: 2026-03-01 14:30 in Seoul is slot 58 of 96, whatever the week start")
    func acceptanceA3() {
        let now = Self.at("2026-03-01 14:30", Self.seoul)
        for weekStart in [WeekStart.sunday, .monday] {
            let grid = TimeGrid(timeZone: Self.seoul, weekStart: weekStart)
            #expect(TimeGrid.slotsPerDay == 96)
            #expect(grid.daySlot(of: now) == 58)
        }
    }

    @Test("A3: the grid ignores the device calendar — a Japanese calendar would say year 8")
    func deviceCalendarPlaysNoPart() {
        let now = Self.at("2026-03-01 14:30", Self.seoul)
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = Self.seoul
        japanese.firstWeekday = 2
        #expect(japanese.component(.year, from: now) == 8) // Reiwa 8 — what Calendar.current could return
        let grid = TimeGrid(timeZone: Self.seoul, weekStart: .monday)
        #expect(grid.day(of: now) == CalendarDate(year: 2026, month: 3, day: 1))
        #expect(grid.dayOfYear(now) == 60)
        #expect(grid.daySlot(of: now) == 58)
    }

    // MARK: Day

    @Test("Small Day widget always draws all 24 hours, even with an incomplete placeholder")
    func dayWidgetSlots() {
        for count in [0, 1, 23, 24, 25, 95, 96] {
            let bins = Array(repeating: 1, count: count)
            let hours = (0..<24).map { TimeGrid.noteCount(in: bins, dot: $0, hourly: true) }
            #expect(hours.reduce(0, +) == count)
            #expect(hours[23] == max(0, count - 92))
            #expect(TimeGrid.noteCount(in: bins, dot: 95, hourly: false) == (count == 96 ? 1 : 0))
        }
        let bins = [1, 2, 3, 4, 5]
        #expect(TimeGrid.noteCount(in: bins, dot: 0, hourly: true) == 10)
        #expect(TimeGrid.noteCount(in: bins, dot: 1, hourly: true) == 5)
        #expect(TimeGrid.noteCount(in: bins, dot: -1, hourly: true) == 0)
        #expect(TimeGrid.noteCount(in: bins, dot: Int.max, hourly: true) == 0)
    }

    @Test func daySlotsByWallClock() {
        let grid = TimeGrid(timeZone: Self.seoul, weekStart: .sunday)
        #expect(grid.daySlot(of: Self.at("2026-03-01 00:00", Self.seoul)) == 0)
        #expect(grid.daySlot(of: Self.at("2026-03-01 00:14:59", Self.seoul)) == 0)
        #expect(grid.daySlot(of: Self.at("2026-03-01 00:15", Self.seoul)) == 1)
        #expect(grid.daySlot(of: Self.at("2026-03-01 23:59:59", Self.seoul)) == 95)
        #expect(grid.daySlot(of: Self.at("2026-03-01 14:30", Self.seoul), minutesPerSlot: 60) == 14)
        #expect(grid.daySlot(of: Self.at("2026-03-01 14:30", Self.seoul), minutesPerSlot: 120) == 7)
    }

    @Test("Daylight saving: slots follow the wall clock, not elapsed time")
    func daylightSaving() {
        let grid = TimeGrid(timeZone: Self.newYork, weekStart: .sunday)
        // 2026-03-08 02:00 → 03:00 in New York: 03:30 is slot 14 although only 2.5 h have passed.
        #expect(grid.daySlot(of: Self.at("2026-03-08 03:30", Self.newYork)) == 14)
        let interval = grid.dayInterval(containing: Self.at("2026-03-08 12:00", Self.newYork))
        #expect(interval.duration == 23 * 3600)
    }

    @Test func dayBoundariesAndConversion() {
        let grid = TimeGrid(timeZone: Self.seoul, weekStart: .sunday)
        let late = Self.at("2026-03-31 23:59:59", Self.seoul)
        let early = Self.at("2026-04-01 00:00", Self.seoul)
        #expect(!grid.isSameDay(late, early))
        #expect(grid.day(of: late) == CalendarDate(year: 2026, month: 3, day: 31))
        #expect(grid.startOfDay(early) == early)
        #expect(grid.date(of: CalendarDate(year: 2026, month: 4, day: 1)!) == early)
        #expect(grid.adding(days: 1, to: CalendarDate(year: 2026, month: 2, day: 28)!) == CalendarDate(year: 2026, month: 3, day: 1))
        #expect(grid.adding(days: 1, to: CalendarDate(year: 2028, month: 2, day: 28)!) == CalendarDate(year: 2028, month: 2, day: 29))
    }

    // MARK: Week

    @Test("Week of 7 days from the user's week start")
    func week() {
        let sunday = TimeGrid(timeZone: Self.seoul, weekStart: .sunday)
        let monday = TimeGrid(timeZone: Self.seoul, weekStart: .monday)
        let wednesday = Self.at("2026-03-04 10:00", Self.seoul) // a Wednesday
        #expect(sunday.weekday(of: CalendarDate(year: 2026, month: 3, day: 4)!) == 4)
        #expect(sunday.weekdayIndex(of: wednesday) == 3)
        #expect(monday.weekdayIndex(of: wednesday) == 2)
        #expect(sunday.week(containing: wednesday).first == CalendarDate(year: 2026, month: 3, day: 1))
        #expect(monday.week(containing: wednesday).first == CalendarDate(year: 2026, month: 3, day: 2))
        #expect(monday.week(containing: wednesday).count == 7)
        let sundayDate = Self.at("2026-03-08 09:00", Self.seoul)
        #expect(monday.weekdayIndex(of: sundayDate) == 6)
        #expect(monday.week(containing: sundayDate).last == CalendarDate(year: 2026, month: 3, day: 8))
    }

    @Test("Week number: week 1 holds January 1, weeks start on the user's day")
    func weekNumber() {
        let monday = TimeGrid(timeZone: Self.seoul, weekStart: .monday)
        let sunday = TimeGrid(timeZone: Self.seoul, weekStart: .sunday)
        // 2026-01-01 is a Thursday.
        #expect(monday.weekNumber(of: Self.at("2026-01-01 12:00", Self.seoul)) == WeekNumber(year: 2026, week: 1))
        #expect(monday.weekNumber(of: Self.at("2026-01-05 12:00", Self.seoul)) == WeekNumber(year: 2026, week: 2))
        #expect(sunday.weekNumber(of: Self.at("2026-01-04 12:00", Self.seoul)) == WeekNumber(year: 2026, week: 2))
        // 2025-12-31 (Wednesday) shares a week with 2026-01-01.
        #expect(monday.weekNumber(of: Self.at("2025-12-31 12:00", Self.seoul)) == WeekNumber(year: 2026, week: 1))
    }

    // MARK: Month

    @Test func month() {
        let grid = TimeGrid(timeZone: Self.seoul, weekStart: .monday)
        #expect(TimeGrid.daysInMonth(year: 2028, month: 2) == 29)
        #expect(TimeGrid.daysInMonth(year: 2026, month: 2) == 28)
        #expect(grid.monthDays(containing: Self.at("2026-04-15 12:00", Self.seoul)).count == 30)
        let jan = Self.at("2026-01-15 12:00", Self.seoul)
        #expect(grid.firstOfMonth(-1, from: jan) == CalendarDate(year: 2025, month: 12, day: 1))
        #expect(grid.firstOfMonth(1, from: jan) == CalendarDate(year: 2026, month: 2, day: 1))
        #expect(grid.firstOfMonth(12, from: jan) == CalendarDate(year: 2027, month: 1, day: 1))
    }

    // MARK: Year

    @Test("Year of 365 or 366 days")
    func year() {
        let grid = TimeGrid(timeZone: Self.seoul, weekStart: .monday)
        #expect(TimeGrid.daysInYear(2026) == 365)
        #expect(TimeGrid.daysInYear(2028) == 366)
        #expect(TimeGrid.daysInYear(2100) == 365)
        #expect(TimeGrid.daysInYear(2000) == 366)
        #expect(grid.yearDays(2028).count == 366)
        #expect(grid.yearDays(2028).last == CalendarDate(year: 2028, month: 12, day: 31))
        #expect(grid.dayOfYear(Self.at("2028-12-31 23:00", Self.seoul)) == 366)
        let progress = grid.yearProgress(at: Self.at("2026-03-01 14:30", Self.seoul))
        #expect(progress == YearProgress(year: 2026, elapsedDays: 59, totalDays: 365))
    }
}
