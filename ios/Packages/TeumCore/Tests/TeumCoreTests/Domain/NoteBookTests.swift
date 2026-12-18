import Foundation
@testable import TeumCore
import Testing

/// The note rules every platform shares.
@Suite("Note book")
struct NoteBookTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let day: TimeInterval = 24 * 60 * 60

    @Test("Saving adds a new note and replaces one with the same id")
    func save() {
        var book = NoteBook()
        let note = DayNote(text: "first")
        let added = book.save(note)
        #expect(added == .added)
        var edited = note
        edited.text = "edited"
        let updated = book.save(edited)
        #expect(updated == .updated(previous: note))
        #expect(book.notes.map(\.text) == ["edited"])
    }

    @Test("The trash keeps a note until it is restored or removed")
    func trash() {
        let note = DayNote(text: "keep me")
        var book = NoteBook(notes: [note, DayNote(text: "other")])
        let trashed = book.moveToTrash(id: note.id, at: Self.now)
        #expect(trashed)
        #expect(book.trash.map(\.id) == [note.id])
        #expect(book.visible.map(\.text) == ["other"])
        #expect(book.note(id: note.id)?.text == "keep me")
        let restored = book.restore(id: note.id)
        #expect(restored)
        #expect(book.trash.isEmpty && book.visible.count == 2)
        let removedID = book.remove(id: note.id)?.id
        #expect(removedID == note.id)
        #expect(book.note(id: note.id) == nil)
        let trashedMissing = book.moveToTrash(id: UUID(), at: Self.now)
        #expect(!trashedMissing)
        let restoredMissing = book.restore(id: UUID())
        #expect(!restoredMissing)
        let removedMissing = book.remove(id: UUID())
        #expect(removedMissing == nil)
    }

    @Test("Purging removes only notes in the trash longer than 30 days")
    func purge() {
        let old = DayNote(text: "old", deletedAt: Self.now.addingTimeInterval(-31 * Self.day))
        let recent = DayNote(text: "recent", deletedAt: Self.now.addingTimeInterval(-29 * Self.day))
        let alive = DayNote(text: "alive")
        var book = NoteBook(notes: [old, recent, alive])
        let purged = book.purgeTrash(now: Self.now).map(\.id)
        #expect(purged == [old.id])
        #expect(book.notes.map(\.id) == [recent.id, alive.id])
        let emptied = book.emptyTrash().map(\.id)
        #expect(emptied == [recent.id])
        #expect(book.notes.map(\.id) == [alive.id])
    }

    @Test("Removing a note frees only the recordings no other note links")
    func orphanedRecordings() {
        let shared = UUID(), own = UUID()
        let original = DayNote(text: "original", audioRecordingIds: [shared])
        let copy = DayNote(text: "copy", audioRecordingIds: [shared, own])
        var book = NoteBook(notes: [original, copy])
        let removed = book.remove(id: copy.id)
        let orphaned = book.orphanedRecordings(of: [removed!])
        #expect(orphaned == [own])
        let removedOriginal = book.remove(id: original.id)
        let nowOrphaned = book.orphanedRecordings(of: [removedOriginal!])
        #expect(nowOrphaned == [shared])
    }

    @Test("Import: new ids are added, existing ids follow the strategy")
    func importStrategies() {
        let existing = DayNote(text: "mine")
        let sameID = DayNote(id: existing.id, date: existing.date, text: "theirs")
        let new = DayNote(text: "new", deletedAt: Self.now)
        let fixedID = UUID()

        var skip = NoteBook(notes: [existing])
        let skipSummary = skip.importNotes([sameID, new], duplicates: .skip)
        #expect(skipSummary == .init(added: 1, skipped: 1))
        #expect(skip.note(id: existing.id)?.text == "mine")
        #expect(skip.note(id: new.id)?.isDeleted == true) // a trashed note stays in the trash

        var replace = NoteBook(notes: [existing])
        let replaceSummary = replace.importNotes([sameID], duplicates: .replace)
        #expect(replaceSummary == .init(replaced: 1))
        #expect(replace.note(id: existing.id)?.text == "theirs")

        var createNew = NoteBook(notes: [existing])
        let createNewSummary = createNew.importNotes([sameID], duplicates: .createNew, newID: { fixedID })
        #expect(createNewSummary == .init(added: 1))
        #expect(createNew.note(id: fixedID)?.text == "theirs")
        #expect(createNew.note(id: existing.id)?.text == "mine")

        var merge = NoteBook(notes: [existing])
        let mergeSummary = merge.importNotes([sameID], duplicates: .merge)
        #expect(mergeSummary == .init(merged: 1))
        #expect(merge.note(id: existing.id)?.text == "mine" + NoteBook.mergeSeparator + "theirs")
        #expect(merge.notes.count == 1)
    }
}
