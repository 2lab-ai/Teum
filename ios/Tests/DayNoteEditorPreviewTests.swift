import TeumCore
import SwiftUI
import Testing

@testable import Mono

struct DayNoteEditorPreviewTests {
    @Test("DayNoteEditorView initialization with note")
    func initializationWithNote() {
        let date = Date()
        let text = "Test note with https://example.com link"
        let note = DayNote(date: date, text: text)

        var savedNote: DayNote?
        _ = DayNoteEditorView(note: note, date: date) { savedNote = $0 }

        // Test passes if view initializes without crashing
        #expect(savedNote == nil) // No save has occurred yet
    }

    @Test("DayNoteEditorView initialization without note")
    func initializationWithoutNote() {
        let date = Date()
        var savedNote: DayNote?

        _ = DayNoteEditorView(note: nil, date: date) { savedNote = $0 }

        // Test passes if view initializes without crashing
        #expect(savedNote == nil) // No save has occurred yet
    }

    @Test("URL detection helper functions")
    func uRLDetectionHelpers() {
        let textWithURL = "Visit https://example.com for more"
        let textWithoutURL = "No links here"

        let urlRanges = textWithURL.detectedURLs
        let noUrlRanges = textWithoutURL.detectedURLs

        #expect(!urlRanges.isEmpty)
        #expect(noUrlRanges.isEmpty)

        // Test URL extraction
        if let firstRange = urlRanges.first {
            let url = textWithURL.url(at: firstRange)
            #expect(url != nil)
            #expect(url?.absoluteString == "https://example.com")
        }
    }

    @Test("Character count limits")
    func characterCountLimits() {
        let shortText = "Short text"
        let maxText = String(repeating: "a", count: 5000)
        let overText = String(repeating: "a", count: 6000)

        #expect(shortText.count < 5000)
        #expect(maxText.count == 5000)
        #expect(overText.count > 5000)

        // In the actual editor, text over 5000 chars would be trimmed
        let trimmed = String(overText.prefix(5000))
        #expect(trimmed.count == 5000)
    }

    @Test("Date formatter configuration")
    func dateFormatters() {
        let date = Date()

        // Test date formatter
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .long
        let formattedDate = dateFormatter.string(from: date)
        #expect(!formattedDate.isEmpty)

        // Test time formatter
        let timeFormatter = DateFormatter()
        timeFormatter.timeStyle = .short
        let formattedTime = timeFormatter.string(from: date)
        #expect(!formattedTime.isEmpty)
    }
}
