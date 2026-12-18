import Foundation
@testable import TeumCore
import Testing

@Suite("Shared mobile rules")
struct SharedRulesTests {
    @Test("Note length uses grapheme clusters and permits embedded NUL")
    func noteCharacters() {
        var note = DayNote(text: " \t\u{1100}\u{1161}e\u{301}🇰🇷👨‍👩‍👧‍👦\n")
        #expect(note.charCount == 4)
        note.text = "가\0나"
        #expect(note.charCount == 3)
        note.text = "\u{00a0}\u{3000}\r\n"
        #expect(!note.hasContent)
        note.mediaAttachmentIds = [UUID()]
        #expect(note.isVisible)
        note.deletedAt = Date()
        #expect(note.hasContent && !note.isVisible)
    }

    @Test("The public limits match the shared rule boundaries")
    func limits() {
        #expect(NoteIntensity.lightMax == 50)
        #expect(NoteIntensity.mediumMax == 150)
        #expect(NoteIntensity(charCount: Int.max) == .dark)
        #expect(NoteIntensity(charCount: Int.min) == .empty)
        #expect(NoteBook.trashRetentionDays == 30)
        #expect(Streak.milestones == [7, 30, 50, 100, 200, 365, 500, 1000])
    }

    @Test("Purging is strict at 30 days, including fractional seconds")
    func trashBoundary() {
        let deleted = Date(timeIntervalSince1970: 1_800_000_000.125)
        let expiry = deleted.addingTimeInterval(30 * 86400)
        let note = DayNote(text: "one", deletedAt: deleted)
        var book = NoteBook(notes: [note])
        let atExpiry = book.purgeTrash(now: expiry)
        #expect(atExpiry.isEmpty)
        let pastExpiry = book.purgeTrash(now: expiry.addingTimeInterval(0.001))
        #expect(pastExpiry == [note])
    }

    @Test("The epoch is a valid milestone date, future notes do not extend the current streak")
    func epochMilestone() {
        let grid = TimeGrid(timeZone: TimeZone(secondsFromGMT: 0)!, weekStart: .sunday)
        let today = Date(timeIntervalSince1970: 0)
        let notes = (-6 ... 23).reversed().map {
            DayNote(date: today.addingTimeInterval(Double($0) * 86400), text: "a")
        }
        let streak = Streak(notes: notes, today: today, grid: grid)
        #expect(streak.currentStreak == 7)
        #expect(streak.longestStreak == 30)
        #expect(streak.milestones[7] == CalendarDate(text: "1970-01-01"))
        #expect(streak.milestones[30] == CalendarDate(text: "1970-01-24"))
    }

    @Test("Invalid weekday cannot be hidden by a valid bit in the same alarm")
    func alarmValidation() {
        #expect(TalkAlarm(hour: 0, minute: 0, weekdays: [1, .min]) == nil)
        #expect(TalkAlarm(hour: 0, minute: 0, weekdays: [7, .max]) == nil)
        #expect(TalkAlarm(hour: .max, minute: 0, weekdays: [7]) == nil)
        #expect(TalkAlarm(hour: 1, minute: .min, weekdays: [7]) == nil)
    }

    @Test("The JSON and typed entry points agree on multilingual text")
    func bridgeCount() throws {
        let text = "  👨‍👩‍👦\0한글\n"
        let response = try TeumBridge.call("count", ["text": text])
        #expect(response["value"] as? Int == DayNote.characterCount(of: text))
    }

    @Test("The bridge rejects unknown operations and never lets fields override the operation")
    func invalidOperation() {
        #expect(throws: TeumBridge.Failure.self) {
            try TeumBridge.call("unknown", ["op": "backup.generate"])
        }
    }
}
