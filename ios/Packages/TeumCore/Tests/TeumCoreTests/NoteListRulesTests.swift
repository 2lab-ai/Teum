import Foundation
@testable import TeumCore
import Testing

@Suite("Shared note list rules")
struct NoteListRulesTests {
    let zone = TimeZone(identifier: "Asia/Seoul")!

    @Test("Short notes join pairwise through the threshold but stop at midnight or media")
    func grouping() {
        let grid = TimeGrid(timeZone: zone, weekStart: .sunday)
        let midnight = TimeGridTests.at("2026-03-02 00:00", zone)
        let times: [TimeInterval] = [180, 120, 60, 0, -60, -120, -180, -240, -300, -361]
        var notes = times.map { DayNote(date: midnight.addingTimeInterval($0), text: "가나") }
        notes[5].audioRecordingIds = [UUID()]
        notes[6].mediaAttachmentIds = [UUID()]
        notes[7].text = "가나다"
        let groups = NoteListRules.groups(notes, grid: grid, maxCharacters: 2, maxGap: 60)
        #expect(groups.map(\.count) == [4, 1, 1, 1, 1, 1, 1])
        #expect(groups.flatMap { $0 } == notes)
        #expect(NoteListRules.groups([], grid: grid, maxCharacters: 2, maxGap: 60).isEmpty)
    }

    @Test("End points are inclusive and Sunday maps to the correct ISO weekday bit")
    func filters() {
        let sunday = TimeGridTests.at("2026-03-01 23:59", zone)
        let monday = sunday.addingTimeInterval(60)
        let posts = [DayNote(date: monday, text: "a"), DayNote(date: sunday, text: "ab")]
        #expect(NoteListRules.filter(posts, timeZone: zone, weekdays: [1]) == [posts[1]])
        #expect(NoteListRules.filter(posts, timeZone: zone, weekdays: [2]) == [posts[0]])
        #expect(NoteListRules.filter(posts, timeZone: zone, weekdays: []) == posts)
        #expect(NoteListRules.filter(posts, timeZone: zone, from: sunday, through: monday,
                                     minCharacters: 1, maxCharacters: 2) == posts)
        #expect(NoteListRules.filter(posts, timeZone: zone, through: monday.addingTimeInterval(-0.0001),
                                     minCharacters: 2, weekdays: [1]) == [posts[1]])
        #expect(NoteListRules.filter(posts, timeZone: zone, from: monday, through: sunday).isEmpty)
    }

    @Test("Text search composes Korean and Latin marks, folds case and accepts NUL")
    func textSearch() {
        let posts = [DayNote(text: "가É\0b"), DayNote(text: "other")]
        let query = "\u{1100}\u{1161}e\u{301}\0B"
        #expect(NoteListRules.filter(posts, timeZone: zone, query: query) == [posts[0]])
    }
}
