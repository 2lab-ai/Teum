import Foundation
import TeumNative

/// The writing streak (연속 기록), computed from notes and never stored (`.prd/01-spec.md` §3.1).
///
/// A day is active when it has at least one visible note (`DayNote.isVisible`), days are
/// `TimeGrid` days. The current streak is the run of consecutive active days that ends today —
/// or yesterday while today has no note yet, because today is not over. Deleting the last note of
/// a day removes that day; missing a whole day resets the streak to 0.
public struct Streak: Equatable, Sendable {
    /// The milestone ladder — the one list for badges and "next goal".
    public static let milestones = (0 ..< 8).map { Int(teum_milestone(Int32($0))) }

    public let currentStreak: Int
    public let longestStreak: Int
    /// Days with at least one visible note.
    public let activeDays: Set<CalendarDate>
    /// Each milestone reached by some run, with the day it was first reached.
    public let milestones: [Int: CalendarDate]

    public init(notes: [DayNote], today: Date, grid: TimeGrid) {
        var days: [Int32: CalendarDate] = [:]
        for note in notes where note.isVisible {
            let day = grid.day(of: note.date)
            days[day.epochDay] = day
        }
        activeDays = Set(days.values)

        // Rust accepts unordered civil days. Each goal returns its first epoch day,
        // or INT32_MIN, which cannot be a key in a CalendarDate dictionary.
        let epochs = Array(days.keys)
        var result = [Int32](repeating: 0, count: 2 + Self.milestones.count)
        teum_streak(epochs, epochs.count, grid.day(of: today).epochDay, &result)
        currentStreak = Int(result[0])
        longestStreak = Int(result[1])
        var reached: [Int: CalendarDate] = [:]
        for (goal, epoch) in zip(Self.milestones, result.dropFirst(2)) {
            reached[goal] = days[epoch]
        }
        milestones = reached
    }

    public var nextMilestone: Int? {
        Self.milestones.first { $0 > currentStreak }
    }

    /// 0…1 from the previous milestone to the next one.
    public var progressToNextMilestone: Double {
        guard let next = nextMilestone else { return 1 }
        let previous = Self.milestones.last { $0 < next } ?? 0
        return min(max(Double(currentStreak - previous) / Double(next - previous), 0), 1)
    }

    public var emoji: String {
        switch currentStreak {
        case 0: "🌱"
        case 1 ... 6: "🔥"
        case 7 ... 29: "🔥✨"
        case 30 ... 99: "🔥🌟"
        case 100 ... 364: "🔥⭐️"
        case 365 ... 999: "🔥💫"
        default: "🔥🌠"
        }
    }

    public static func milestoneTitle(for days: Int) -> String? {
        switch days {
        case 7: "Week Warrior"
        case 30: "Monthly Master"
        case 50: "Halfway Hero"
        case 100: "Century Club"
        case 200: "Double Century"
        case 365: "Year Champion"
        case 500: "500 Day Legend"
        case 1000: "Thousand Day Titan"
        default: nil
        }
    }
}
