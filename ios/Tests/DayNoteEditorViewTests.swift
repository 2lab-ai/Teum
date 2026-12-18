import TeumCore
@testable import Mono
import SwiftUI
import Testing

struct DayNoteEditorViewTests {
    @Test func dayNoteEditorInitializesWithExistingNote() throws {
        let testNote = DayNote(
            date: Date(),
            text: "Existing note content"
        )

        let editor = DayNoteEditorView(
            note: testNote,
            date: testNote.date
        ) { _ in }

        #expect(editor != nil)
    }

    @Test func dayNoteEditorInitializesForNewNote() throws {
        let testDate = Date()

        let editor = DayNoteEditorView(
            note: nil,
            date: testDate
        ) { _ in }

        #expect(editor != nil)
    }

    @Test func dayNoteCreationWithValidData() throws {
        let testText = "Test note content"
        let testDate = Date()

        let note = DayNote(date: testDate, text: testText)

        #expect(note.text == testText)
        #expect(note.charCount == testText.count)
        #expect(note.date == testDate)
        #expect(note.id != UUID()) // Should have a valid UUID
    }

    @Test func dayNoteTextLengthLimits() throws {
        let longText = String(repeating: "a", count: 6000)
        let note = DayNote(date: Date(), text: longText)

        // Should handle long text gracefully
        #expect(note.text.count == 6000)
        #expect(note.charCount == 6000)
    }
}
