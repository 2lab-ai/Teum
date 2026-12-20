import Foundation
import TeumNative

/// The user's first day of the week — the one setting the week grid depends on (`.prd/01-spec.md` §2-1).
public enum WeekStart: Int, Sendable, CaseIterable {
    /// Gregorian weekday numbers: 1 = Sunday … 7 = Saturday.
    case sunday = 1
    case monday = 2
}

public struct WeekNumber: Hashable, Sendable {
    /// The year the week belongs to (the last days of December can be week 1 of the next year).
    public let year: Int
    public let week: Int

    public init(year: Int, week: Int) {
        self.year = year
        self.week = week
    }
}

public struct YearProgress: Hashable, Sendable {
    public let year: Int
    /// Whole days already over: 0 on January 1.
    public let elapsedDays: Int
    /// 365, or 366 in a leap year.
    public let totalDays: Int

    public init(year: Int, elapsedDays: Int, totalDays: Int) {
        self.year = year
        self.elapsedDays = elapsedDays
        self.totalDays = totalDays
    }
}

/// The time grid every Teum screen and widget draws (`.prd/01-spec.md` §2, promise 1):
/// a day of 96 quarter-hour slots, a week of 7 days, a year of 365 (leap year 366) days.
///
/// Always the proleptic Gregorian calendar in the time zone given here; the device's calendar
/// (Japanese, Buddhist, …), locale and first-weekday setting play no part. The week starts on
/// the user's `weekStart`. Slots follow the wall clock, so on a daylight-saving day 03:30 is
/// still slot 14 although only 2½ hours have passed.
public struct TimeGrid: Sendable {
    public static let minutesPerSlot = 15
    public static let slotsPerDay = 24 * 60 / minutesPerSlot

    /// The storage format is always quarter-hour counts, including small widget placeholders.
    public static func noteCount(in slots: [Int], dot: Int, hourly: Bool) -> Int {
        let stride = hourly ? 60 / minutesPerSlot : 1
        guard (0..<(slotsPerDay / stride)).contains(dot) else { return 0 }
        return slots.dropFirst(dot * stride).prefix(stride).reduce(0, +)
    }

    public let timeZone: TimeZone
    public let weekStart: WeekStart
    private let calendar: Calendar

    public init(timeZone: TimeZone, weekStart: WeekStart) {
        self.timeZone = timeZone
        self.weekStart = weekStart
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = weekStart.rawValue
        calendar.minimumDaysInFirstWeek = 1
        self.calendar = calendar
    }

    // MARK: Day

    /// The slot `date` falls in, by wall-clock time: 0 ..< 1440 / `minutesPerSlot`.
    /// With the default 15 minutes, 0 ..< 96; also used with 60 (24 hours) and 120 (12 two-hour slots).
    public func daySlot(of date: Date, minutesPerSlot: Int = TimeGrid.minutesPerSlot) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let slot = teum_day_slot(Int32(c.hour!), Int32(c.minute!), Int32(clamping: minutesPerSlot))
        precondition(slot >= 0, "slots must divide the day")
        return Int(slot)
    }

    public func startOfDay(_ date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    /// From this day's midnight to the next one (23 or 25 hours on daylight-saving days).
    public func dayInterval(containing date: Date) -> DateInterval {
        let start = calendar.startOfDay(for: date)
        let next = calendar.date(byAdding: .day, value: 1, to: start)!
        return DateInterval(start: start, end: next)
    }

    public func isSameDay(_ a: Date, _ b: Date) -> Bool {
        calendar.isDate(a, inSameDayAs: b)
    }

    public func day(of date: Date) -> CalendarDate {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return CalendarDate(year: c.year!, month: c.month!, day: c.day!)!
    }

    /// Midnight at the start of `day`.
    public func date(of day: CalendarDate) -> Date {
        calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))!
    }

    public func adding(days: Int, to day: CalendarDate) -> CalendarDate {
        self.day(of: calendar.date(byAdding: .day, value: days, to: date(of: day))!)
    }

    // MARK: Week

    /// Gregorian weekday: 1 = Sunday … 7 = Saturday (fixed, not locale-dependent).
    public func weekday(of day: CalendarDate) -> Int {
        calendar.component(.weekday, from: date(of: day))
    }

    /// Position of `date` in its week: 0 = the user's first day … 6.
    public func weekdayIndex(of date: Date) -> Int {
        let weekday = calendar.component(.weekday, from: date)
        return Int(teum_weekday_index(Int32(weekday), Int32(weekStart.rawValue)))
    }

    /// The 7 days of the week containing `date`, starting on `weekStart`.
    public func week(containing date: Date) -> [CalendarDate] {
        let first = adding(days: -weekdayIndex(of: date), to: day(of: date))
        return (0 ..< 7).map { adding(days: $0, to: first) }
    }

    /// Week 1 is the week (starting on `weekStart`) that contains January 1.
    public func weekNumber(of date: Date) -> WeekNumber {
        let c = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return WeekNumber(year: c.yearForWeekOfYear!, week: c.weekOfYear!)
    }

    // MARK: Month

    public static func daysInMonth(year: Int, month: Int) -> Int {
        Int(teum_days_in_month(Int32(year), Int32(clamping: month)))
    }

    /// Every day of the month `date` falls in.
    public func monthDays(containing date: Date) -> [CalendarDate] {
        let d = day(of: date)
        return (1 ... Self.daysInMonth(year: d.year, month: d.month)).map { CalendarDate(year: d.year, month: d.month, day: $0)! }
    }

    /// The first day of the month `months` away from `date`'s month (negative = earlier).
    public func firstOfMonth(_ months: Int, from date: Date) -> CalendarDate {
        let d = day(of: date)
        let index = d.year * 12 + (d.month - 1) + months
        return CalendarDate(year: index / 12, month: index % 12 + 1, day: 1)!
    }

    // MARK: Year

    public static func daysInYear(_ year: Int) -> Int {
        Int(teum_days_in_year(Int32(year)))
    }

    /// 1 on January 1 … 365 or 366.
    public func dayOfYear(_ date: Date) -> Int {
        let day = day(of: date)
        return Int(teum_day_of_year(Int32(day.year), Int32(day.month), Int32(day.day)))
    }

    /// Every day of `year`, January 1 first.
    public func yearDays(_ year: Int) -> [CalendarDate] {
        let first = CalendarDate(year: year, month: 1, day: 1)!
        return (0 ..< Self.daysInYear(year)).map { adding(days: $0, to: first) }
    }

    public func yearProgress(at date: Date) -> YearProgress {
        let year = day(of: date).year
        return YearProgress(year: year, elapsedDays: dayOfYear(date) - 1, totalDays: Self.daysInYear(year))
    }
}
