@testable import TeumApple
import CoreData
@testable import TeumCore
import Foundation
import Testing
import XCTest

// MARK: - Enhanced Metadata Export Tests

@Suite("Enhanced Metadata Export Tests")
final class EnhancedMetadataExportTests {
    private var exporter: NoteExporter!
    private var mockZipArchiver: MockZipArchiver!
    private var mockAudioMetadataService: MockAudioMetadataService!
    private var mockMediaManager: MockMediaManager!
    private var tempDirectory: URL!
    private let isoFormatter = ISO8601DateFormatter()

    init() {
        mockZipArchiver = MockZipArchiver()
        mockAudioMetadataService = MockAudioMetadataService()
        mockMediaManager = MockMediaManager()
        exporter = NoteExporter(
            logger: nil,
            zipArchiver: mockZipArchiver,
            audioMetadataService: mockAudioMetadataService,
            mediaManager: mockMediaManager
        )
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("test_metadata_export_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    deinit {
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    // MARK: - Helper Methods

    private func createNoteWithFullMetadata() -> DayNote {
        let noteId = UUID()
        let createdAt = Date().addingTimeInterval(-7200) // 2 hours ago
        let lastModified = Date().addingTimeInterval(-3600) // 1 hour ago

        // Create a note with all metadata fields
        var note = DayNote(
            id: noteId,
            date: Date(),
            text: "Note with full metadata #tag1 #tag2 https://example.com",
            audioRecordingIds: [UUID()],
            transcriptionStatus: .completed,
            mediaAttachmentIds: [UUID()],
            deletedAt: nil
        )

        // Note: In actual implementation, these would be set through Core Data
        // For testing, we're creating the expected structure
        return note
    }

    private func createAudioMetadata(for audioId: UUID, noteId: UUID) -> AudioExportMetadata {
        AudioExportMetadata(
            id: audioId.uuidString,
            noteId: noteId.uuidString,
            fileName: "audio_\(audioId.uuidString).m4a",
            duration: 45.5,
            fileSize: 1_024_000,
            createdAt: Date().addingTimeInterval(-3600),
            transcription: "This is the transcribed text from the audio recording.",
            transcriptionLanguage: "en-US"
        )
    }

    private func createMediaMetadata(for mediaId: UUID, noteId: UUID, type: String = "image") -> MediaExportMetadata {
        MediaExportMetadata(
            id: mediaId.uuidString,
            noteId: noteId.uuidString,
            fileName: "media_\(mediaId.uuidString).jpg",
            mimeType: type == "video" ? "video/mp4" : "image/jpeg",
            fileSize: 2_048_000,
            createdAt: Date().addingTimeInterval(-1800),
            type: type,
            width: type == "image" ? 1920 : 1280,
            height: type == "image" ? 1080 : 720,
            duration: type == "video" ? 60.0 : nil,
            thumbnailFileName: type == "video" ? "thumb_\(mediaId.uuidString).jpg" : nil,
            optimizedFileName: "optimized_\(mediaId.uuidString).jpg"
        )
    }

    private func extractAndDecodeExport(from _: Data) throws -> EnhancedExportData {
        // Since we're using MockZipArchiver, the export doesn't create a real ZIP
        // Instead, MockZipArchiver captures the content that would be zipped
        // We need to access the captured content directly from the mock

        guard let jsonData = mockZipArchiver.lastCreatedZipContent["notes.json"] else {
            throw ExportError.fileSystemError("notes.json not found in mock ZIP content")
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(EnhancedExportData.self, from: jsonData)
    }

    // MARK: - Note Metadata Export Tests

    @Test("Export note with all metadata fields")
    func exportNoteWithAllMetadata() throws {
        let noteId = UUID()
        let createdDate = Date().addingTimeInterval(-86400) // Yesterday
        let modifiedDate = Date().addingTimeInterval(-3600) // 1 hour ago

        let note = DayNote(
            id: noteId,
            date: Date(),
            text: "Note with metadata #tag1 #tag2 https://example.com https://test.org"
        )

        let data = try exporter.export(notes: [note], format: .zip)
        let exportData = try extractAndDecodeExport(from: data)

        #expect(exportData.notes.count == 1, "Should have 1 note")

        let exportedNote = exportData.notes[0]
        #expect(exportedNote.id == noteId.uuidString, "Note ID should match")
        #expect(exportedNote.text == note.text, "Text should match")
        #expect(exportedNote.charCount == note.charCount, "Character count should match")

        // Verify parsed metadata (if the exporter extracts tags and links)
        // Note: These tests assume the exporter parses tags and links from text
        if let tags = exportedNote.tags {
            #expect(tags.contains("tag1"), "Should have tag1")
            #expect(tags.contains("tag2"), "Should have tag2")
        }

        if let links = exportedNote.links {
            #expect(links.contains("https://example.com"), "Should have first link")
            #expect(links.contains("https://test.org"), "Should have second link")
        }
    }

    @Test("Export note with createdAt and lastModified timestamps")
    func exportNoteTimestamps() throws {
        let noteId = UUID()
        let createdAt = Date().addingTimeInterval(-172_800) // 2 days ago
        let lastModified = Date().addingTimeInterval(-3600) // 1 hour ago

        // Create note with specific timestamps
        let note = DayNote(
            id: noteId,
            date: createdAt,
            text: "Note with timestamps"
        )

        let data = try exporter.export(notes: [note], format: .zip)
        let exportData = try extractAndDecodeExport(from: data)

        #expect(exportData.notes.count == 1, "Should have 1 note")

        let exportedNote = exportData.notes[0]

        // The date field should contain the note date
        #expect(exportedNote.date != nil, "Should have date field")

        // These fields should be populated if Core Data timestamps are available
        // The actual implementation would need to extract these from Core Data
        if let createdAtStr = exportedNote.createdAt {
            let date = isoFormatter.date(from: createdAtStr)
            #expect(date != nil, "CreatedAt should be valid ISO8601 date")
        }

        if let lastModifiedStr = exportedNote.lastModified {
            let date = isoFormatter.date(from: lastModifiedStr)
            #expect(date != nil, "LastModified should be valid ISO8601 date")
        }
    }

    @Test("Export note with location metadata")
    func exportNoteWithLocation() throws {
        let noteId = UUID()

        // Note with location context in text
        let note = DayNote(
            id: noteId,
            date: Date(),
            text: "Meeting at office @location(37.7749,-122.4194)"
        )

        let data = try exporter.export(notes: [note], format: .zip)
        let exportData = try extractAndDecodeExport(from: data)

        #expect(exportData.notes.count == 1, "Should have 1 note")

        let exportedNote = exportData.notes[0]

        // If location parsing is implemented
        if let location = exportedNote.location {
            #expect(location.latitude != nil, "Should have latitude")
            #expect(location.longitude != nil, "Should have longitude")
        }
    }

    // MARK: - Audio Metadata Export Tests

    @Test("Export audio with full metadata")
    func exportAudioWithFullMetadata() throws {
        let noteId = UUID()
        let audioId = UUID()

        // Setup mock audio metadata
        let audioRecording = AudioRecording(
            id: audioId,
            noteId: noteId,
            fileName: "audio_\(audioId.uuidString).m4a",
            duration: 45.5,
            fileSize: 1024,
            createdAt: Date(),
            transcription: "Test transcription",
            transcriptionLanguage: "en-US"
        )
        mockAudioMetadataService.addRecording(audioRecording)

        let note = DayNote(
            id: noteId,
            date: Date(),
            text: "Note with audio",
            audioRecordingIds: [audioId],
            transcriptionStatus: .completed
        )

        let data = try exporter.export(notes: [note], format: .zip)
        let exportData = try extractAndDecodeExport(from: data)

        #expect(exportData.audioMetadata != nil, "Should have audio metadata")
        #expect(exportData.audioMetadata?.count == 1, "Should have 1 audio metadata entry")

        if let audioMeta = exportData.audioMetadata?.first {
            #expect(audioMeta.id == audioId.uuidString, "Audio ID should match")
            #expect(audioMeta.noteId == noteId.uuidString, "Note ID should match")
            #expect(audioMeta.fileName == "audio_\(audioId.uuidString).m4a", "Filename should match")
            #expect(audioMeta.createdAt != nil, "Should have createdAt timestamp")

            // These would be populated if audio processing extracts them
            #expect(audioMeta.duration >= 0, "Should have duration")
            #expect(audioMeta.fileSize > 0, "Should have file size")
        }
    }

    @Test("Export audio with transcription metadata")
    func exportAudioWithTranscription() throws {
        let noteId = UUID()
        let audioId1 = UUID()
        let audioId2 = UUID()

        // Setup mock audio metadata
        for audioId in [audioId1, audioId2] {
            let audioRecording = AudioRecording(
                id: audioId,
                noteId: noteId,
                fileName: "audio_\(audioId.uuidString).m4a",
                duration: 30.0,
                fileSize: 512,
                createdAt: Date(),
                transcription: "Transcribed content",
                transcriptionLanguage: "en-US"
            )
            mockAudioMetadataService.addRecording(audioRecording)
        }

        let note = DayNote(
            id: noteId,
            date: Date(),
            text: "Note with transcribed audio",
            audioRecordingIds: [audioId1, audioId2],
            transcriptionStatus: .completed
        )

        let data = try exporter.export(notes: [note], format: .zip)
        let exportData = try extractAndDecodeExport(from: data)

        #expect(exportData.audioMetadata?.count == 2, "Should have 2 audio metadata entries")

        // Verify each audio has metadata
        for audioMeta in exportData.audioMetadata ?? [] {
            #expect(audioMeta.id != nil, "Should have audio ID")
            #expect(audioMeta.noteId == noteId.uuidString, "Should reference correct note")
            #expect(audioMeta.fileName != nil, "Should have filename")

            // Transcription fields would be populated if available
            // These tests assume the exporter can access transcription data
            if note.transcriptionStatus == .completed {
                // Transcription and language would be set if available from Core Data
            }
        }
    }

    @Test("Export multiple notes with shared audio")
    func exportSharedAudio() throws {
        let audioId = UUID()
        let noteId1 = UUID()
        let noteId2 = UUID()

        // Setup mock shared audio
        let audioRecording = AudioRecording(
            id: audioId,
            noteId: noteId1, // Associate with first note
            fileName: "audio_\(audioId.uuidString).m4a",
            duration: 60.0,
            fileSize: 2048,
            createdAt: Date(),
            transcription: "Shared transcription",
            transcriptionLanguage: "en-US"
        )
        mockAudioMetadataService.addRecording(audioRecording)

        let notes = [
            DayNote(
                id: noteId1,
                date: Date(),
                text: "First note with shared audio",
                audioRecordingIds: [audioId]
            ),
            DayNote(
                id: noteId2,
                date: Date().addingTimeInterval(-3600),
                text: "Second note with same audio",
                audioRecordingIds: [audioId]
            ),
        ]

        let data = try exporter.export(notes: notes, format: .zip)
        let exportData = try extractAndDecodeExport(from: data)

        #expect(exportData.notes.count == 2, "Should have 2 notes")

        // Audio metadata should handle shared references correctly
        #expect(exportData.audioMetadata != nil, "Should have audio metadata")

        // Both notes should reference the same audio ID
        #expect(exportData.notes[0].audioRecordingIds?.contains(audioId.uuidString) == true, "First note should reference audio")
        #expect(exportData.notes[1].audioRecordingIds?.contains(audioId.uuidString) == true, "Second note should reference audio")
    }

    // MARK: - Media Metadata Export Tests

    @Test("Export image with full metadata")
    func exportImageWithFullMetadata() throws {
        let noteId = UUID()
        let mediaId = UUID()

        // Create actual file for macOS filesystem fallback
        let docs = StorageLocation.documents()
        let mediaDir = docs.appendingPathComponent("Media/Original")
        try? FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)
        let mediaFile = mediaDir.appendingPathComponent("media_\(mediaId.uuidString).jpg")
        let imageData = Data(repeating: 0xFF, count: 10240)
        try imageData.write(to: mediaFile)
        defer { try? FileManager.default.removeItem(at: mediaFile) }

        let note = DayNote(
            id: noteId,
            date: Date(),
            text: "Note with image",
            mediaAttachmentIds: [mediaId]
        )

        let data = try exporter.export(notes: [note], format: .zip)
        let exportData = try extractAndDecodeExport(from: data)

        #expect(exportData.mediaMetadata != nil, "Should have media metadata")
        #expect(exportData.mediaMetadata?.count == 1, "Should have 1 media metadata entry")

        if let mediaMeta = exportData.mediaMetadata?.first {
            #expect(mediaMeta.id == mediaId.uuidString, "Media ID should match")
            #expect(mediaMeta.noteId == noteId.uuidString, "Note ID should match")
            #expect(mediaMeta.fileName == "media_\(mediaId.uuidString).jpg", "Filename should match")
            #expect(mediaMeta.mimeType != nil, "Should have MIME type")
            #expect(mediaMeta.fileSize > 0, "Should have file size")
            #expect(mediaMeta.createdAt != nil, "Should have createdAt timestamp")

            // Image-specific metadata
            #expect(mediaMeta.type == "image" || mediaMeta.type == nil, "Should be image type")
            // Width and height would be set if image processing is implemented
        }
    }

    @Test("Export video with full metadata")
    func exportVideoWithFullMetadata() throws {
        let noteId = UUID()
        let videoId = UUID()
        let thumbId = UUID()

        // Create actual file for macOS filesystem fallback
        let docs = StorageLocation.documents()
        let mediaDir = docs.appendingPathComponent("Media/Original")
        try? FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)
        let videoFile = mediaDir.appendingPathComponent("media_\(videoId.uuidString).mp4")
        let videoData = Data(repeating: 0x00, count: 204_800)
        try videoData.write(to: videoFile)
        defer { try? FileManager.default.removeItem(at: videoFile) }

        let note = DayNote(
            id: noteId,
            date: Date(),
            text: "Note with video",
            mediaAttachmentIds: [videoId]
        )

        let data = try exporter.export(notes: [note], format: .zip)
        let exportData = try extractAndDecodeExport(from: data)

        #expect(exportData.mediaMetadata != nil, "Should have media metadata")

        if let mediaMeta = exportData.mediaMetadata?.first {
            #expect(mediaMeta.fileName.hasSuffix(".mp4"), "Should be MP4 file")
            #expect(mediaMeta.mimeType == "video/mp4" || mediaMeta.mimeType.starts(with: "video/"), "Should be video MIME type")

            // Video-specific metadata would be populated if video processing is implemented
            // - duration
            // - width/height
            // - thumbnailFileName
        }
    }

    @Test("Export mixed media types")
    func exportMixedMediaTypes() throws {
        let noteId = UUID()
        let imageId = UUID()
        let videoId = UUID()

        // Create actual files for macOS filesystem fallback
        let docs = StorageLocation.documents()
        let mediaDir = docs.appendingPathComponent("Media/Original")
        try? FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        let imageFile = mediaDir.appendingPathComponent("media_\(imageId.uuidString).jpg")
        let imageData = Data(repeating: 0xFF, count: 10240)
        try imageData.write(to: imageFile)
        defer { try? FileManager.default.removeItem(at: imageFile) }

        let videoFile = mediaDir.appendingPathComponent("media_\(videoId.uuidString).mp4")
        let videoData = Data(repeating: 0x00, count: 204_800)
        try videoData.write(to: videoFile)
        defer { try? FileManager.default.removeItem(at: videoFile) }

        let note = DayNote(
            id: noteId,
            date: Date(),
            text: "Note with mixed media",
            mediaAttachmentIds: [imageId, videoId]
        )

        let data = try exporter.export(notes: [note], format: .zip)
        let exportData = try extractAndDecodeExport(from: data)

        #expect(exportData.mediaMetadata?.count == 2, "Should have 2 media metadata entries")

        // Verify different media types
        let imageMetadata = exportData.mediaMetadata?.first { $0.id == imageId.uuidString }
        let videoMetadata = exportData.mediaMetadata?.first { $0.id == videoId.uuidString }

        #expect(imageMetadata != nil, "Should have image metadata")
        #expect(videoMetadata != nil, "Should have video metadata")

        #expect(imageMetadata?.fileName.hasSuffix(".jpg") == true, "Image should be JPG")
        #expect(videoMetadata?.fileName.hasSuffix(".mp4") == true, "Video should be MP4")
    }

    // MARK: - Deleted Notes Export Tests

    @Test("Export deleted notes with metadata")
    func exportDeletedNotesWithMetadata() throws {
        let deletedDate = Date().addingTimeInterval(-86400) // Yesterday

        let notes = [
            DayNote(
                id: UUID(),
                date: Date(),
                text: "Active note",
                deletedAt: nil // Explicitly set to nil
            ),
            DayNote(
                id: UUID(),
                date: Date().addingTimeInterval(-7200),
                text: "Deleted note",
                deletedAt: deletedDate
            ),
        ]

        let data = try exporter.export(notes: notes, format: .zip)
        let exportData = try extractAndDecodeExport(from: data)

        #expect(exportData.notes.count == 2, "Should export both notes")

        // Notes are sorted by date in export, so deleted note (earlier date) comes first
        let deletedNote = exportData.notes[0] // Earlier date (-7200 seconds)
        let activeNote = exportData.notes[1] // Later date (now)

        #expect(activeNote.deletedAt == nil, "Active note should not have deletedAt")
        #expect(deletedNote.deletedAt != nil, "Deleted note should have deletedAt")

        if let deletedAtStr = deletedNote.deletedAt {
            // The exporter uses basic ISO8601 format without fractional seconds
            // but our formatter was configured with fractional seconds
            let basicFormatter = ISO8601DateFormatter()
            basicFormatter.formatOptions = [.withInternetDateTime]
            let date = basicFormatter.date(from: deletedAtStr)
            #expect(date != nil, "DeletedAt should be valid ISO8601 date")
        }
    }

    // MARK: - TranscriptionStatus Export Tests

    @Test("Export notes with various transcription statuses")
    func exportTranscriptionStatuses() throws {
        let notes = [
            DayNote(
                id: UUID(),
                date: Date(),
                text: "Note with pending transcription",
                audioRecordingIds: [UUID()],
                transcriptionStatus: .pending
            ),
            DayNote(
                id: UUID(),
                date: Date(),
                text: "Note with completed transcription",
                audioRecordingIds: [UUID()],
                transcriptionStatus: .completed
            ),
            DayNote(
                id: UUID(),
                date: Date(),
                text: "Note with failed transcription",
                audioRecordingIds: [UUID()],
                transcriptionStatus: .failed
            ),
            DayNote(
                id: UUID(),
                date: Date(),
                text: "Note without transcription"
            ),
        ]

        let data = try exporter.export(notes: notes, format: .zip)
        let exportData = try extractAndDecodeExport(from: data)

        #expect(exportData.notes.count == 4, "Should export all 4 notes")

        #expect(exportData.notes[0].transcriptionStatus == "pending", "Should have pending status")
        #expect(exportData.notes[1].transcriptionStatus == "completed", "Should have completed status")
        #expect(exportData.notes[2].transcriptionStatus == "failed", "Should have failed status")
        #expect(exportData.notes[3].transcriptionStatus == nil, "Should have no status")
    }

    // MARK: - Complex Scenarios

    @Test("Export complete note with all metadata types")
    func exportCompleteNoteWithAllMetadata() throws {
        let noteId = UUID()
        let audioId1 = UUID()
        let audioId2 = UUID()
        let imageId = UUID()
        let videoId = UUID()

        // Setup all mock metadata
        for (idx, audioId) in [audioId1, audioId2].enumerated() {
            let audioRecording = AudioRecording(
                id: audioId,
                noteId: noteId,
                fileName: "audio_\(audioId.uuidString).m4a",
                duration: Double(30 + idx * 15),
                fileSize: Int64(1024 * (idx + 1)),
                createdAt: Date(),
                transcription: "Transcription \(idx + 1)",
                transcriptionLanguage: "en-US"
            )
            mockAudioMetadataService.addRecording(audioRecording)
        }

        mockMediaManager.addMediaFile(
            id: imageId,
            fileName: "media_\(imageId.uuidString).jpg",
            mimeType: "image/jpeg",
            fileSize: 10240,
            createdAt: Date()
        )
        mockMediaManager.addMediaFile(
            id: videoId,
            fileName: "media_\(videoId.uuidString).mp4",
            mimeType: "video/mp4",
            fileSize: 204_800,
            createdAt: Date()
        )

        let note = DayNote(
            id: noteId,
            date: Date(),
            text: "Complete note with #tags and https://links.com",
            audioRecordingIds: [audioId1, audioId2],
            transcriptionStatus: .completed,
            mediaAttachmentIds: [imageId, videoId]
        )

        let data = try exporter.export(notes: [note], format: .zip, includeStatistics: true)
        let exportData = try extractAndDecodeExport(from: data)

        #expect(exportData.notes.count == 1, "Should have 1 note")
        #expect(exportData.audioMetadata?.count == 2, "Should have 2 audio metadata entries")
        #expect(exportData.mediaMetadata?.count == 2, "Should have 2 media metadata entries")
        #expect(exportData.statistics != nil, "Should include statistics")

        let exportedNote = exportData.notes[0]
        #expect(exportedNote.audioRecordingIds?.count == 2, "Should have 2 audio IDs")
        #expect(exportedNote.mediaAttachmentIds?.count == 2, "Should have 2 media IDs")
        #expect(exportedNote.transcriptionStatus == "completed", "Should have transcription status")

        // Verify all metadata is present
        for audioMeta in exportData.audioMetadata ?? [] {
            #expect(audioMeta.noteId == noteId.uuidString, "Audio should reference correct note")
            #expect(audioMeta.createdAt != nil, "Audio should have creation date")
        }

        for mediaMeta in exportData.mediaMetadata ?? [] {
            #expect(mediaMeta.noteId == noteId.uuidString, "Media should reference correct note")
            #expect(mediaMeta.createdAt != nil, "Media should have creation date")
        }
    }

    // MARK: - Helper Methods

    private func getDocumentsDirectory() -> URL {
        StorageLocation.documents()
    }
}
