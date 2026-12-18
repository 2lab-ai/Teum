import TeumCore
import Foundation
@testable import TeumApple
import Testing

@Suite("Metadata Schema Validation Tests")
struct MetadataSchemaTests {
    // MARK: - AudioRecording Schema Tests

    @Test("AudioRecording validation sanitizes filename")
    func audioRecordingSanitizesFilename() {
        let recording = AudioRecording(
            id: UUID(),
            noteId: UUID(),
            fileName: "../../../dangerous/path.m4a",
            duration: 60.0,
            fileSize: 1024
        )

        let result = SchemaValidation.audioRecording(recording)

        #expect(result.value != nil)
        #expect(result.value?.fileName == "dangerous_path.m4a")
        #expect(result.errors.count == 1)
        #expect(result.errors.first?.contains("sanitized fileName") == true)
    }

    @Test("AudioRecording validation fixes negative duration")
    func audioRecordingFixesNegativeDuration() {
        let recording = AudioRecording(
            id: UUID(),
            noteId: UUID(),
            fileName: "audio.m4a",
            duration: -10.5,
            fileSize: 1024
        )

        let result = SchemaValidation.audioRecording(recording)

        #expect(result.value?.duration == 0)
        #expect(result.errors.contains { $0.contains("invalid duration") })
    }

    @Test("AudioRecording validation fixes infinite duration")
    func audioRecordingFixesInfiniteDuration() {
        let recording = AudioRecording(
            id: UUID(),
            noteId: UUID(),
            fileName: "audio.m4a",
            duration: .infinity,
            fileSize: 1024
        )

        let result = SchemaValidation.audioRecording(recording)

        #expect(result.value?.duration == 0)
        #expect(result.errors.contains { $0.contains("invalid duration") })
    }

    @Test("AudioRecording validation fixes NaN duration")
    func audioRecordingFixesNaNDuration() {
        let recording = AudioRecording(
            id: UUID(),
            noteId: UUID(),
            fileName: "audio.m4a",
            duration: .nan,
            fileSize: 1024
        )

        let result = SchemaValidation.audioRecording(recording)

        #expect(result.value?.duration == 0)
        #expect(result.errors.contains { $0.contains("invalid duration") })
    }

    @Test("AudioRecording validation fixes negative file size")
    func audioRecordingFixesNegativeFileSize() {
        let recording = AudioRecording(
            id: UUID(),
            noteId: UUID(),
            fileName: "audio.m4a",
            duration: 60.0,
            fileSize: -500
        )

        let result = SchemaValidation.audioRecording(recording)

        #expect(result.value?.fileSize == 0)
        #expect(result.errors.contains { $0.contains("negative fileSize") })
    }

    @Test("AudioRecording validation preserves valid data")
    func audioRecordingPreservesValidData() {
        let id = UUID()
        let noteId = UUID()
        let createdAt = Date()
        let recording = AudioRecording(
            id: id,
            noteId: noteId,
            fileName: "valid_audio.m4a",
            duration: 120.5,
            fileSize: 2048,
            createdAt: createdAt,
            transcription: "Test transcription",
            transcriptionLanguage: "en-US"
        )

        let result = SchemaValidation.audioRecording(recording)

        #expect(result.value?.id == id)
        #expect(result.value?.noteId == noteId)
        #expect(result.value?.fileName == "valid_audio.m4a")
        #expect(result.value?.duration == 120.5)
        #expect(result.value?.fileSize == 2048)
        #expect(result.value?.createdAt == createdAt)
        #expect(result.value?.transcription == "Test transcription")
        #expect(result.value?.transcriptionLanguage == "en-US")
        #expect(result.errors.isEmpty)
        #expect(result.isValid)
    }

    // MARK: - MediaAttachment Schema Tests

    @Test("MediaAttachment validation sanitizes all filenames")
    func mediaAttachmentSanitizesFilenames() {
        let attachment = MediaAttachment(
            id: UUID(),
            noteId: UUID(),
            type: .image,
            originalFileName: "../../original.jpg",
            thumbnailFileName: "../thumb.jpg",
            optimizedFileName: "opt/../image.jpg",
            fileSize: 1024
        )

        let result = SchemaValidation.mediaAttachment(attachment)

        #expect(result.value?.originalFileName == "original.jpg")
        #expect(result.value?.thumbnailFileName == "thumb.jpg")
        #expect(result.value?.optimizedFileName == "opt_image.jpg")
        #expect(result.errors.count == 3)
    }

    @Test("MediaAttachment validation fixes negative dimensions")
    func mediaAttachmentFixesNegativeDimensions() {
        let attachment = MediaAttachment(
            id: UUID(),
            noteId: UUID(),
            type: .image,
            originalFileName: "image.jpg",
            thumbnailFileName: nil,
            optimizedFileName: nil,
            fileSize: 1024,
            width: -100,
            height: -200
        )

        let result = SchemaValidation.mediaAttachment(attachment)

        #expect(result.value?.width == nil)
        #expect(result.value?.height == nil)
        #expect(result.errors.count == 2)
        #expect(result.errors.contains { $0.contains("negative width") })
        #expect(result.errors.contains { $0.contains("negative height") })
    }

    @Test("MediaAttachment validation fixes invalid video duration")
    func mediaAttachmentFixesInvalidDuration() {
        let testCases: [(TimeInterval, String)] = [
            (-.infinity, "negative infinity"),
            (.infinity, "positive infinity"),
            (.nan, "NaN"),
            (-10.0, "negative value"),
        ]

        for (duration, description) in testCases {
            let attachment = MediaAttachment(
                id: UUID(),
                noteId: UUID(),
                type: .video,
                originalFileName: "video.mp4",
                thumbnailFileName: nil,
                optimizedFileName: nil,
                fileSize: 1024,
                width: nil,
                height: nil,
                duration: duration
            )

            let result = SchemaValidation.mediaAttachment(attachment)

            #expect(result.value?.duration == nil, "Failed for \(description)")
            #expect(result.errors.contains { $0.contains("invalid duration") }, "Failed for \(description)")
        }
    }

    @Test("MediaAttachment validation fixes negative file size")
    func mediaAttachmentFixesNegativeFileSize() {
        let attachment = MediaAttachment(
            id: UUID(),
            noteId: UUID(),
            type: .image,
            originalFileName: "image.jpg",
            thumbnailFileName: nil,
            optimizedFileName: nil,
            fileSize: -1000
        )

        let result = SchemaValidation.mediaAttachment(attachment)

        #expect(result.value?.fileSize == 0)
        #expect(result.errors.contains { $0.contains("negative fileSize") })
    }

    @Test("MediaAttachment validation preserves valid data")
    func mediaAttachmentPreservesValidData() {
        let id = UUID()
        let noteId = UUID()
        let createdAt = Date()
        let attachment = MediaAttachment(
            id: id,
            noteId: noteId,
            type: .video,
            originalFileName: "video.mp4",
            thumbnailFileName: "thumb.jpg",
            optimizedFileName: "optimized.mp4",
            fileSize: 5_000_000,
            width: 1920,
            height: 1080,
            duration: 60.5,
            createdAt: createdAt
        )

        let result = SchemaValidation.mediaAttachment(attachment)

        #expect(result.value?.id == id)
        #expect(result.value?.noteId == noteId)
        #expect(result.value?.type == .video)
        #expect(result.value?.originalFileName == "video.mp4")
        #expect(result.value?.thumbnailFileName == "thumb.jpg")
        #expect(result.value?.optimizedFileName == "optimized.mp4")
        #expect(result.value?.fileSize == 5_000_000)
        #expect(result.value?.width == 1920)
        #expect(result.value?.height == 1080)
        #expect(result.value?.duration == 60.5)
        #expect(result.value?.createdAt == createdAt)
        #expect(result.errors.isEmpty)
        #expect(result.isValid)
    }

    // MARK: - DayNote Schema Tests

    @Test("DayNote validation removes duplicate audio IDs")
    func dayNoteRemovesDuplicateAudioIds() {
        let id1 = UUID()
        let id2 = UUID()
        let note = DayNote(
            id: UUID(),
            date: Date(),
            text: "Test",
            audioRecordingIds: [id1, id2, id1, id2, id1]
        )

        let result = NoteSchemas.dayNote(note)

        #expect(result.value?.audioRecordingIds == [id1, id2])
        #expect(result.errors.contains { $0.contains("removed duplicate audioRecordingIds") })
    }

    @Test("DayNote validation removes duplicate media IDs")
    func dayNoteRemovesDuplicateMediaIds() {
        let id1 = UUID()
        let id2 = UUID()
        let id3 = UUID()
        let note = DayNote(
            id: UUID(),
            date: Date(),
            text: "Test",
            mediaAttachmentIds: [id1, id2, id3, id2, id1, id3]
        )

        let result = NoteSchemas.dayNote(note)

        #expect(result.value?.mediaAttachmentIds == [id1, id2, id3])
        #expect(result.errors.contains { $0.contains("removed duplicate mediaAttachmentIds") })
    }

    @Test("DayNote validation preserves order when removing duplicates")
    func dayNotePreservesOrderWhenRemovingDuplicates() {
        let ids = (0 ..< 5).map { _ in UUID() }
        let note = DayNote(
            id: UUID(),
            date: Date(),
            text: "Test",
            audioRecordingIds: [ids[3], ids[1], ids[4], ids[1], ids[0], ids[3]]
        )

        let result = NoteSchemas.dayNote(note)

        #expect(result.value?.audioRecordingIds == [ids[3], ids[1], ids[4], ids[0]])
    }

    @Test("DayNote validation preserves valid data")
    func dayNotePreservesValidData() {
        let id = UUID()
        let date = Date()
        let audioIds = [UUID(), UUID()]
        let mediaIds = [UUID()]
        let deletedAt = Date()

        let note = DayNote(
            id: id,
            date: date,
            text: "Test note",
            audioRecordingIds: audioIds,
            transcriptionStatus: .completed,
            mediaAttachmentIds: mediaIds,
            deletedAt: deletedAt
        )

        let result = NoteSchemas.dayNote(note)

        #expect(result.value?.id == id)
        #expect(result.value?.date == date)
        #expect(result.value?.text == "Test note")
        #expect(result.value?.charCount == 9)
        #expect(result.value?.audioRecordingIds == audioIds)
        #expect(result.value?.transcriptionStatus == .completed)
        #expect(result.value?.mediaAttachmentIds == mediaIds)
        #expect(result.value?.deletedAt == deletedAt)
        #expect(result.errors.isEmpty)
        #expect(result.isValid)
    }

    // MARK: - Edge Cases

    @Test("Schema validation handles empty filenames")
    func schemaValidationHandlesEmptyFilenames() {
        let recording = AudioRecording(
            id: UUID(),
            noteId: UUID(),
            fileName: "",
            duration: 60.0,
            fileSize: 1024
        )

        let result = SchemaValidation.audioRecording(recording)

        #expect(result.value?.fileName == "unknown")
    }

    @Test("Schema validation handles unicode in filenames")
    func schemaValidationHandlesUnicodeFilenames() {
        let recording = AudioRecording(
            id: UUID(),
            noteId: UUID(),
            fileName: "音声_録音_🎵.m4a",
            duration: 60.0,
            fileSize: 1024
        )

        let result = SchemaValidation.audioRecording(recording)

        #expect(result.value?.fileName == "音声_録音_🎵.m4a")
        #expect(result.errors.isEmpty)
    }

    @Test("Schema validation handles very long text")
    func schemaValidationHandlesLongText() {
        let longText = String(repeating: "a", count: 100_000)
        let note = DayNote(
            id: UUID(),
            date: Date(),
            text: longText
        )

        let result = NoteSchemas.dayNote(note)

        #expect(result.value?.charCount == 100_000)
        #expect(result.value?.text.count == 100_000)
    }

    // MARK: - Performance Tests

    @Test("Schema validation performance with large dataset")
    func schemaValidationPerformance() {
        let recordings = (0 ..< 1000).map { index in
            AudioRecording(
                id: UUID(),
                noteId: UUID(),
                fileName: "../file_\(index).m4a",
                duration: Double.random(in: -100 ... 1000),
                fileSize: Int64.random(in: -1000 ... 10000)
            )
        }

        let startTime = Date()
        for recording in recordings {
            _ = SchemaValidation.audioRecording(recording)
        }
        let elapsed = Date().timeIntervalSince(startTime)

        // Should validate 1000 recordings in under 1 second
        #expect(elapsed < 1.0, "Validation too slow: \(elapsed) seconds")
    }
}
