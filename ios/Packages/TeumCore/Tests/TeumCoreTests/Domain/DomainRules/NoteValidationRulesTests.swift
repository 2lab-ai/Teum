@testable import TeumCore
import Foundation
import Testing

@Suite("NoteValidationRules Tests")
struct NoteValidationRulesTests {
    @Test("Validate note text within limits")
    func validateNoteTextWithinLimits() {
        let shortText = "Hello"
        let result = NoteValidationRules.validateNoteText(shortText)

        #expect(result == .success)
    }

    @Test("Validate note text exceeds maximum length")
    func validateNoteTextExceedsMaximum() {
        let longText = String(repeating: "a", count: NoteValidationRules.maxCharacterCount + 1)
        let result = NoteValidationRules.validateNoteText(longText)

        if case let .failure(error) = result {
            #expect(error == .exceedsMaxLength)
        } else {
            Issue.record("Expected validation to fail")
        }
    }

    @Test("A note is visible when it is not in the trash and has text, audio or a photo")
    func visibility() {
        #expect(!DayNote(text: "").isVisible)
        #expect(!DayNote(text: "  \n\t ").isVisible) // whitespace is not text
        #expect(DayNote(text: "Today was great!").isVisible)
        #expect(DayNote(text: "", audioRecordingIds: [UUID()]).isVisible)
        #expect(DayNote(text: "", mediaAttachmentIds: [UUID()]).isVisible)
        #expect(!DayNote(text: "in the trash", deletedAt: Date()).isVisible)
        #expect(!DayNote(text: "", audioRecordingIds: [], mediaAttachmentIds: []).isVisible)
    }

    @Test("charCount is derived from the text, trimmed, and never trusted from storage")
    func charCountIsDerived() throws {
        var note = DayNote(text: "  hello \n")
        #expect(note.charCount == 5)
        note.text = "한글 🎯"
        #expect(note.charCount == 4)
        let stored = try JSONEncoder().encode(note)
        let tampered = String(data: stored, encoding: .utf8)!.replacingOccurrences(of: "\"charCount\":4", with: "\"charCount\":99")
        #expect(tampered.contains("99"))
        #expect(try JSONDecoder().decode(DayNote.self, from: Data(tampered.utf8)).charCount == 4)
    }

    @Test("Intensity levels")
    func intensity() {
        #expect(NoteIntensity(charCount: 0) == .empty)
        #expect(NoteIntensity(charCount: 25) == .light)
        #expect(NoteIntensity(charCount: 50) == .light)
        #expect(NoteIntensity(charCount: 51) == .medium)
        #expect(NoteIntensity(charCount: 150) == .medium)
        #expect(NoteIntensity(charCount: 151) == .dark)
        #expect(NoteIntensity(charCount: 1000) == .dark)
    }
}
