import TeumCore
import Foundation

public struct DateRangeFilter: Equatable {
    public let start: Date
    public let end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    public static func lastWeek(from now: Date = Date()) -> DateRangeFilter {
        let end = now
        let start = Calendar.current.date(byAdding: .day, value: -7, to: end)!
        return DateRangeFilter(start: start, end: end)
    }

    public static func lastMonth(from now: Date = Date()) -> DateRangeFilter {
        let end = now
        let start = Calendar.current.date(byAdding: .month, value: -1, to: end)!
        return DateRangeFilter(start: start, end: end)
    }

    public static func lastYear(from now: Date = Date()) -> DateRangeFilter {
        let end = now
        let start = Calendar.current.date(byAdding: .year, value: -1, to: end)!
        return DateRangeFilter(start: start, end: end)
    }
}

public struct NoteSearchStatistics: Equatable {
    public let totalNotes: Int
    public let totalCharacters: Int
    public let averageLength: Int
    public let longestStreak: Int
    public let mostProductiveWeekday: Int
    public let weekdayDistribution: [Int: Int]

    public init(totalNotes: Int, totalCharacters: Int, averageLength: Int, longestStreak: Int, mostProductiveWeekday: Int, weekdayDistribution: [Int: Int]) {
        self.totalNotes = totalNotes
        self.totalCharacters = totalCharacters
        self.averageLength = averageLength
        self.longestStreak = longestStreak
        self.mostProductiveWeekday = mostProductiveWeekday
        self.weekdayDistribution = weekdayDistribution
    }
}

/// iOS-independent search and statistics service for notes
public final class NoteSearchService {
    public init() {}

    public func filter(
        notes: [DayNote],
        query: String? = nil,
        dateRange: DateRangeFilter? = nil,
        minCharacters: Int? = nil,
        maxCharacters: Int? = nil,
        weekdays: Set<Int>? = nil
    ) -> [DayNote] {
        NoteListRules.filter(
            notes, timeZone: .current, query: query,
            from: dateRange?.start, through: dateRange?.end,
            minCharacters: minCharacters, maxCharacters: maxCharacters, weekdays: weekdays
        )
    }

    public func statistics(for notes: [DayNote]) -> NoteSearchStatistics {
        let totalNotes = notes.count
        let totalCharacters = notes.reduce(0) { $0 + $1.charCount }
        let averageLength = totalNotes > 0 ? totalCharacters / totalNotes : 0

        let longestStreak = Self.longestStreak(notes: notes)
        let weekdayStats = Self.weekdayDistribution(notes: notes)
        let mostProductiveDay = weekdayStats.max { $0.value < $1.value }?.key ?? 1

        return NoteSearchStatistics(
            totalNotes: totalNotes,
            totalCharacters: totalCharacters,
            averageLength: averageLength,
            longestStreak: longestStreak,
            mostProductiveWeekday: mostProductiveDay,
            weekdayDistribution: weekdayStats
        )
    }

    private static func longestStreak(notes: [DayNote]) -> Int {
        Streak(notes: notes, today: Date(), grid: .onThisDevice).longestStreak
    }

    private static func weekdayDistribution(notes: [DayNote]) -> [Int: Int] {
        var result: [Int: Int] = [:]
        let cal = Calendar.current
        for note in notes {
            let weekday = cal.component(.weekday, from: note.date)
            result[weekday, default: 0] += 1
        }
        return result
    }
}
