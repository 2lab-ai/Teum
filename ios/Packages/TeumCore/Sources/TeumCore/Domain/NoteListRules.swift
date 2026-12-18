import Foundation
import TeumNative

/// The caller supplies the display order and time zone. Neither operation changes either.
public enum NoteListRules {
    /// Adjacent notes can form a chain even if the first and last are farther apart than maxGap.
    public static func groups(
        _ notes: [DayNote],
        grid: TimeGrid,
        maxCharacters: Int,
        maxGap: TimeInterval
    ) -> [[DayNote]] {
        guard let first = notes.first else { return [] }
        var groups = [[first]]
        for (previous, next) in zip(notes, notes.dropFirst()) {
            let media = previous.hasMediaAttachments || previous.hasAudioRecording
                || next.hasMediaAttachments || next.hasAudioRecording
            let join = teum_join(
                Int32(clamping: previous.charCount), Int32(clamping: next.charCount), Int32(clamping: maxCharacters),
                previous.date.timeIntervalSince(next.date), maxGap,
                grid.isSameDay(previous.date, next.date) ? 1 : 0, media ? 1 : 0
            )
            if join != 0 {
                groups[groups.count - 1].append(next)
            } else {
                groups.append([next])
            }
        }
        return groups
    }

    /// Date and character bounds are inclusive. The app uses Sunday = 1, Rust uses ISO Monday = 1.
    public static func filter(
        _ notes: [DayNote],
        timeZone: TimeZone,
        query: String? = nil,
        from: Date? = nil,
        through: Date? = nil,
        minCharacters: Int? = nil,
        maxCharacters: Int? = nil,
        weekdays: Set<Int>? = nil
    ) -> [DayNote] {
        let grid = TimeGrid(timeZone: timeZone, weekStart: .monday)
        var mask: Int32 = 0
        if let weekdays, !weekdays.isEmpty {
            for day in weekdays where (1 ... 7).contains(day) {
                mask |= 1 << teum_weekday_index(Int32(day), Int32(WeekStart.monday.rawValue))
            }
            guard mask != 0 else { return [] }
        }
        let start = from.map(microseconds) ?? Int64.min
        let end = through.map(microseconds) ?? Int64.max
        let minCount = Int32(clamping: minCharacters ?? 0)
        let maxCount = Int32(clamping: maxCharacters ?? .max)
        // Preserve Swift's canonical equivalence for composed/decomposed Korean and Latin text.
        let needle = Array((query ?? "").precomposedStringWithCanonicalMapping.utf8)
        return notes.filter { note in
            let weekday = mask == 0 ? 1 : Int32(grid.weekdayIndex(of: note.date) + 1)
            guard teum_matches(
                microseconds(note.date), start, end, Int32(clamping: note.charCount),
                minCount, maxCount, weekday, mask
            ) != 0 else { return false }
            guard !needle.isEmpty else { return true }
            var text = note.text.precomposedStringWithCanonicalMapping
            return text.withUTF8 { teum_contains($0.baseAddress, $0.count, needle, needle.count) != 0 }
        }
    }

    private static func microseconds(_ date: Date) -> Int64 {
        let value = (date.timeIntervalSince1970 * 1_000_000).rounded()
        return Int64(exactly: value) ?? (value < 0 ? .min : .max)
    }
}
