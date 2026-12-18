@testable import TeumCore
import Foundation
import Testing

@Suite("DayNote Tests")
struct DayNoteTests {
    @Test("DayNote initialization with all fields")
    func dayNoteFullInit() {
        let id = UUID()
        let createdAt = Date()
        let deletedAt = Date().addingTimeInterval(3600)

        let audioRecordingId = UUID()
        let mediaAttachmentId = UUID()

        let dayNote = DayNote(
            id: id,
            date: createdAt,
            text: "Test note content",
            audioRecordingIds: [audioRecordingId],
            transcriptionStatus: .completed,
            mediaAttachmentIds: [mediaAttachmentId],
            deletedAt: deletedAt
        )

        #expect(dayNote.id == id)
        #expect(dayNote.date == createdAt)
        #expect(dayNote.text == "Test note content")
        #expect(dayNote.charCount == 17)
        #expect(dayNote.audioRecordingIds?.count == 1)
        #expect(dayNote.transcriptionStatus == .completed)
        #expect(dayNote.mediaAttachmentIds?.count == 1)
        #expect(dayNote.deletedAt == deletedAt)
        #expect(dayNote.hasAudioRecording == true)
        #expect(dayNote.hasMediaAttachments == true)
        #expect(dayNote.isDeleted == true)
    }

    @Test("DayNote initialization with minimal fields")
    func dayNoteMinimalInit() {
        let id = UUID()
        let date = Date()

        let dayNote = DayNote(
            id: id,
            date: date,
            text: "Simple note",
            audioRecordingIds: nil,
            transcriptionStatus: nil,
            mediaAttachmentIds: nil,
            deletedAt: nil
        )

        #expect(dayNote.id == id)
        #expect(dayNote.date == date)
        #expect(dayNote.text == "Simple note")
        #expect(dayNote.charCount == 11)
        #expect(dayNote.audioRecordingIds == nil)
        #expect(dayNote.transcriptionStatus == nil)
        #expect(dayNote.mediaAttachmentIds == nil)
        #expect(dayNote.deletedAt == nil)
        #expect(dayNote.hasAudioRecording == false)
        #expect(dayNote.hasMediaAttachments == false)
        #expect(dayNote.isDeleted == false)
    }

    @Test("DayNote date formatting")
    func dayNoteDateFormatting() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let date = formatter.date(from: "2025-01-01")!

        let dayNote = DayNote(
            id: UUID(),
            date: date,
            text: "New Year's note"
        )

        #expect(dayNote.date == date)

        let calendar = Calendar.current
        let components = calendar.dateComponents([.year, .month, .day], from: dayNote.date)
        #expect(components.year == 2025)
        #expect(components.month == 1)
        #expect(components.day == 1)
    }

    @Test("DayNote with multiple audio recordings")
    func dayNoteMultipleAudioRecordings() {
        let noteId = UUID()
        let audioId1 = UUID()
        let audioId2 = UUID()

        let dayNote = DayNote(
            id: noteId,
            date: Date(),
            text: "Note with multiple recordings",
            audioRecordingIds: [audioId1, audioId2],
            transcriptionStatus: .processing,
            mediaAttachmentIds: nil,
            deletedAt: nil
        )

        #expect(dayNote.audioRecordingIds?.count == 2)
        #expect(dayNote.audioRecordingIds?[0] == audioId1)
        #expect(dayNote.audioRecordingIds?[1] == audioId2)
        #expect(dayNote.transcriptionStatus == .processing)
        #expect(dayNote.hasAudioRecording == true)
    }

    @Test("DayNote with multiple media attachments")
    func dayNoteMultipleMediaAttachments() {
        let noteId = UUID()
        let mediaId1 = UUID()
        let mediaId2 = UUID()
        let mediaId3 = UUID()

        let dayNote = DayNote(
            id: noteId,
            date: Date(),
            text: "Note with multiple attachments",
            audioRecordingIds: nil,
            transcriptionStatus: nil,
            mediaAttachmentIds: [mediaId1, mediaId2, mediaId3],
            deletedAt: nil
        )

        #expect(dayNote.mediaAttachmentIds?.count == 3)
        #expect(dayNote.mediaAttachmentIds?[0] == mediaId1)
        #expect(dayNote.mediaAttachmentIds?[1] == mediaId2)
        #expect(dayNote.mediaAttachmentIds?[2] == mediaId3)
        #expect(dayNote.hasMediaAttachments == true)
    }

    @Test("DayNote deletion status")
    func dayNoteDeletionStatus() {
        let createdAt = Date()
        let deletedAt = Date().addingTimeInterval(86400) // 1 day later

        let deletedNote = DayNote(
            id: UUID(),
            date: createdAt,
            text: "This note will be deleted",
            audioRecordingIds: nil,
            transcriptionStatus: nil,
            mediaAttachmentIds: nil,
            deletedAt: deletedAt
        )

        let activeNote = DayNote(
            id: UUID(),
            date: createdAt,
            text: "This note is active",
            audioRecordingIds: nil,
            transcriptionStatus: nil,
            mediaAttachmentIds: nil,
            deletedAt: nil
        )

        #expect(deletedNote.deletedAt != nil)
        #expect(activeNote.deletedAt == nil)
        #expect(deletedNote.isDeleted == true)
        #expect(activeNote.isDeleted == false)

        // Check if deletion timestamp is after creation
        if let deleted = deletedNote.deletedAt {
            #expect(deleted > createdAt)
        }
    }

    @Test("DayNote character count")
    func dayNoteCharacterCount() {
        let tests = [
            ("", 0),
            ("Hello", 5),
            ("Hello World", 11),
            ("Special chars: !@#$%", 20),
            ("Emoji: 😀🎉", 9),
            ("Multi-line\ntext\nhere", 20), // 10 + 1 + 4 + 1 + 4 = 20
            ("   Trimmed spaces   ", 14), // leading and trailing whitespace does not count
        ]

        for (text, expectedCount) in tests {
            let dayNote = DayNote(
                id: UUID(),
                date: Date(),
                text: text
            )

            #expect(dayNote.charCount == expectedCount)
        }
    }

    @Test("DayNote transcription status combinations")
    func dayNoteTranscriptionStatusCombinations() {
        let noteId = UUID()

        // No audio recordings
        let noAudioNote = DayNote(
            id: noteId,
            date: Date(),
            text: "No audio",
            audioRecordingIds: nil,
            transcriptionStatus: nil,
            mediaAttachmentIds: nil,
            deletedAt: nil
        )
        #expect(noAudioNote.transcriptionStatus == nil)
        #expect(noAudioNote.hasAudioRecording == false)

        // Audio with pending transcription
        let pendingNote = DayNote(
            id: noteId,
            date: Date(),
            text: "Pending transcription",
            audioRecordingIds: [UUID()],
            transcriptionStatus: .pending,
            mediaAttachmentIds: nil,
            deletedAt: nil
        )
        #expect(pendingNote.transcriptionStatus == .pending)
        #expect(pendingNote.hasAudioRecording == true)

        // Audio with processing transcription
        let processingNote = DayNote(
            id: noteId,
            date: Date(),
            text: "Processing transcription",
            audioRecordingIds: [UUID()],
            transcriptionStatus: .processing,
            mediaAttachmentIds: nil,
            deletedAt: nil
        )
        #expect(processingNote.transcriptionStatus == .processing)

        // Audio with completed transcription
        let completedNote = DayNote(
            id: noteId,
            date: Date(),
            text: "Completed transcription",
            audioRecordingIds: [UUID()],
            transcriptionStatus: .completed,
            mediaAttachmentIds: nil,
            deletedAt: nil
        )
        #expect(completedNote.transcriptionStatus == .completed)

        // Audio with failed transcription
        let failedNote = DayNote(
            id: noteId,
            date: Date(),
            text: "Failed transcription",
            audioRecordingIds: [UUID()],
            transcriptionStatus: .failed,
            mediaAttachmentIds: nil,
            deletedAt: nil
        )
        #expect(failedNote.transcriptionStatus == .failed)
    }
}
