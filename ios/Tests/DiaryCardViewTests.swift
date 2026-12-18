import TeumCore
@testable import Mono
import SwiftUI
import Testing

struct DiaryCardViewTests {
    @Test func diaryCardDisplaysNoteText() throws {
        let testNote = DayNote(
            id: UUID(),
            date: Date(),
            text: "Test note content"
        )

        #expect(testNote.text == "Test note content")
        #expect(testNote.charCount == 17)
    }

    @Test func diaryCardTimeFormatting() throws {
        let now = Date()
        let oneHourAgo = now.addingTimeInterval(-3600)
        let oneDayAgo = now.addingTimeInterval(-86400)

        let recentNote = DayNote(date: oneHourAgo, text: "Recent note")
        let oldNote = DayNote(date: oneDayAgo, text: "Old note")

        // Test that notes have different dates
        #expect(recentNote.date != oldNote.date)
        #expect(recentNote.date > oldNote.date)
    }

    @Test func diaryCardHandlesEmptyText() throws {
        let emptyNote = DayNote(date: Date(), text: "")
        #expect(emptyNote.charCount == 0)
        #expect(emptyNote.text.isEmpty)
    }
}

@MainActor
struct NoteImagePageTests {
    @Test func textAndEmojiFitOneOpaquePortraitCard() throws {
        let image = try #require(NoteImagePages.render("오늘의 생각 📝\nOne thought at a time.").first)
        #expect(image.cgImage?.width == 1080)
        #expect(image.cgImage?.height == 1350)
        #expect(image.pngData()?.isEmpty == false)
    }

    @Test func longNotesFlowOntoMultipleImages() {
        let pages = NoteImagePages.render(String(repeating: "하루 한 줄 🖋️\n", count: 50))
        #expect(pages.count > 1)
        #expect(pages.allSatisfy { $0.size == CGSize(width: 1080, height: 1350) })
    }

    @Test func refuseEmptyOrOversizeInsteadOfCopyingPartialContent() {
        #expect(NoteImagePages.render("  \n ").isEmpty)
        #expect(NoteImagePages.render(String(repeating: "A\n", count: 1000)).isEmpty)
    }
}
