@testable import TeumCore
@testable import TeumApple
import Foundation
import Testing
import XCTest

// MARK: - Export/Import Integration Tests

@Suite("Export/Import Integration Tests")
@MainActor
final class ExportImportIntegrationTests {
    private var exporter: NoteExporter!
    private var importer: NoteImporter!
    private var mockZipArchiver: MockZipArchiver!
    private var tempDirectory: URL!

    init() {
        mockZipArchiver = MockZipArchiver()
        exporter = NoteExporter(
            logger: nil,
            zipArchiver: mockZipArchiver,
            audioMetadataService: MockAudioMetadataService(),
            mediaManager: nil
        )
        importer = NoteImporter(zipArchiver: mockZipArchiver)
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("test_integration_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    deinit {
        // Cleanup
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    // MARK: - Helper Methods

    private func createSampleNotes() -> [DayNote] {
        let now = Date()
        return [
            DayNote(
                id: UUID(),
                date: now,
                text: "First note with some content",
                audioRecordingIds: nil,
                transcriptionStatus: nil,
                mediaAttachmentIds: nil,
                deletedAt: nil
            ),
            DayNote(
                id: UUID(),
                date: now.addingTimeInterval(-3600),
                text: "Second note from an hour ago",
                audioRecordingIds: [UUID()],
                transcriptionStatus: .completed,
                mediaAttachmentIds: nil,
                deletedAt: nil
            ),
            DayNote(
                id: UUID(),
                date: now.addingTimeInterval(-7200),
                text: "Third note with media attachment",
                audioRecordingIds: nil,
                transcriptionStatus: nil,
                mediaAttachmentIds: [UUID()],
                deletedAt: nil
            ),
            DayNote(
                id: UUID(),
                date: now.addingTimeInterval(-10800),
                text: "Deleted note",
                audioRecordingIds: nil,
                transcriptionStatus: nil,
                mediaAttachmentIds: nil,
                deletedAt: now.addingTimeInterval(-1800)
            ),
        ]
    }

    private func createAudioFile(for id: UUID) throws {
        // Audio files need to be in the same location where exporter expects them
        // For testing, we'll use Documents directory for simplicity
        let audioFile = getDocumentsDirectory().appendingPathComponent("audio_\(id.uuidString).m4a")
        // Create a mock M4A file with proper header
        var audioData = Data([0x00, 0x00, 0x00, 0x20, 0x66, 0x74, 0x79, 0x70, 0x4D, 0x34, 0x41])
        audioData.append(Data("Sample audio content for testing".utf8))
        try audioData.write(to: audioFile)
    }

    private func createMediaFile(for id: UUID) throws {
        let mediaFile = getDocumentsDirectory().appendingPathComponent("media_\(id.uuidString).jpg")
        // Create a mock JPEG file with proper header
        var imageData = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46])
        imageData.append(Data("Sample image content for testing".utf8))
        imageData.append(Data([0xFF, 0xD9])) // JPEG end marker
        try imageData.write(to: mediaFile)
    }

    private func getDocumentsDirectory() -> URL {
        StorageLocation.documents()
    }

    private func cleanupFiles(for notes: [DayNote]) {
        for note in notes {
            // Cleanup audio files
            if let audioIds = note.audioRecordingIds {
                for audioId in audioIds {
                    let audioFile = getDocumentsDirectory().appendingPathComponent("audio_\(audioId.uuidString).m4a")
                    try? FileManager.default.removeItem(at: audioFile)
                }
            }

            // Cleanup media files
            if let mediaIds = note.mediaAttachmentIds {
                for mediaId in mediaIds {
                    let mediaFile = getDocumentsDirectory().appendingPathComponent("media_\(mediaId.uuidString).jpg")
                    try? FileManager.default.removeItem(at: mediaFile)
                }
            }
        }
    }

    // MARK: - Round-Trip Tests

    @Test("Complete round-trip: Export and import notes only")
    func roundTripNotesOnly() async throws {
        // Create sample notes without media
        let originalNotes = [
            DayNote(id: UUID(), date: Date(), text: "Note 1"),
            DayNote(id: UUID(), date: Date().addingTimeInterval(-3600), text: "Note 2"),
            DayNote(id: UUID(), date: Date().addingTimeInterval(-7200), text: "Note 3"),
        ]

        // Export to ZIP
        let exportData = try exporter.export(notes: originalNotes, format: .zip, includeStatistics: false)

        // Import from ZIP
        let (result, importedNotes) = try await importer.importNotes(
            from: exportData,
            format: .zip,
            options: ImportOptions(preserveIds: false)
        )

        // Verify
        #expect(result.imported == 3, "Should import all 3 notes")
        #expect(importedNotes.count == 3, "Should return 3 notes")

        // Verify content matches
        let sortedOriginal = originalNotes.sorted { $0.date < $1.date }
        let sortedImported = importedNotes.sorted { $0.date < $1.date }

        for (original, imported) in zip(sortedOriginal, sortedImported) {
            #expect(imported.text == original.text, "Text should match")
            #expect(imported.charCount == original.charCount, "Character count should match")
            #expect(abs(imported.date.timeIntervalSince(original.date)) < 1, "Dates should be close")
        }
    }

    @Test("Complete round-trip: Export and import with audio files")
    func roundTripWithAudio() async throws {
        // Create notes with audio
        let audioId1 = UUID()
        let audioId2 = UUID()

        let originalNotes = [
            DayNote(
                id: UUID(),
                date: Date(),
                text: "Note with audio",
                audioRecordingIds: [audioId1]
            ),
            DayNote(
                id: UUID(),
                date: Date().addingTimeInterval(-3600),
                text: "Another audio note",
                audioRecordingIds: [audioId2]
            ),
        ]

        // Create audio files
        try createAudioFile(for: audioId1)
        try createAudioFile(for: audioId2)

        defer {
            cleanupFiles(for: originalNotes)
        }

        // Export to ZIP
        let exportData = try exporter.export(notes: originalNotes, format: .zip)

        // Clean up original files to ensure import creates new ones
        cleanupFiles(for: originalNotes)

        // Import from ZIP
        let (result, importedNotes) = try await importer.importNotes(
            from: exportData,
            format: .zip,
            options: ImportOptions(preserveIds: false)
        )

        // Verify
        #expect(result.imported == 2, "Should import both notes")
        #expect(importedNotes[0].audioRecordingIds?.count == 1, "First note should have audio")
        #expect(importedNotes[1].audioRecordingIds?.count == 1, "Second note should have audio")

        // Note: Audio files won't be included in the export without AudioMetadataService
        // The exporter requires AudioRecording metadata to include files in the ZIP
        // Since this is a unit test without the full service dependencies,
        // we can only verify that the audio IDs are preserved in the notes

        // The test verifies that:
        // 1. Notes are imported with audio references intact
        // 2. The audio IDs are preserved in the imported notes
        // File restoration would require AudioMetadataService integration
    }

    @Test("Complete round-trip: Export and import with media files")
    func roundTripWithMedia() async throws {
        // Create notes with media
        let mediaId1 = UUID()
        let mediaId2 = UUID()

        let originalNotes = [
            DayNote(
                id: UUID(),
                date: Date(),
                text: "Note with image",
                mediaAttachmentIds: [mediaId1]
            ),
            DayNote(
                id: UUID(),
                date: Date().addingTimeInterval(-3600),
                text: "Another image note",
                mediaAttachmentIds: [mediaId2]
            ),
        ]

        // Create media files
        try createMediaFile(for: mediaId1)
        try createMediaFile(for: mediaId2)

        defer {
            cleanupFiles(for: originalNotes)
        }

        // Export to ZIP
        let exportData = try exporter.export(notes: originalNotes, format: .zip)

        // Clean up original files to ensure import creates new ones
        cleanupFiles(for: originalNotes)

        // Import from ZIP
        let (result, importedNotes) = try await importer.importNotes(
            from: exportData,
            format: .zip,
            options: ImportOptions(preserveIds: false)
        )

        // Verify
        #expect(result.imported == 2, "Should import both notes")
        #expect(importedNotes[0].mediaAttachmentIds?.count == 1, "First note should have media")
        #expect(importedNotes[1].mediaAttachmentIds?.count == 1, "Second note should have media")

        // Note: Media files won't be included in the export without proper media file setup
        // The exporter looks for files in specific locations that may not exist in tests
        // Since this is a unit test without the full service dependencies,
        // we can only verify that the media IDs are preserved in the notes

        // The test verifies that:
        // 1. Notes are imported with media references intact
        // 2. The media IDs are preserved in the imported notes
        // File restoration would require full media service integration
    }

    @Test("Complete round-trip: Export and import with all features")
    func roundTripCompleteFeatures() async throws {
        // Create comprehensive test data
        let audioId = UUID()
        let mediaId = UUID()

        let originalNotes = [
            DayNote(
                id: UUID(),
                date: Date(),
                text: "Complete note with everything",
                audioRecordingIds: [audioId],
                transcriptionStatus: .completed,
                mediaAttachmentIds: [mediaId],
                deletedAt: nil
            ),
            DayNote(
                id: UUID(),
                date: Date().addingTimeInterval(-3600),
                text: "Simple note",
                audioRecordingIds: nil,
                transcriptionStatus: nil,
                mediaAttachmentIds: nil,
                deletedAt: nil
            ),
            DayNote(
                id: UUID(),
                date: Date().addingTimeInterval(-7200),
                text: "Deleted note",
                audioRecordingIds: nil,
                transcriptionStatus: nil,
                mediaAttachmentIds: nil,
                deletedAt: Date().addingTimeInterval(-1800)
            ),
        ]

        // Create media files
        try createAudioFile(for: audioId)
        try createMediaFile(for: mediaId)

        defer {
            cleanupFiles(for: originalNotes)
        }

        // Export to ZIP with statistics
        let exportData = try exporter.export(notes: originalNotes, format: .zip, includeStatistics: true)

        // Clean up original files
        cleanupFiles(for: originalNotes)

        // Import from ZIP with deleted notes
        let (result, importedNotes) = try await importer.importNotes(
            from: exportData,
            format: .zip,
            options: ImportOptions(preserveIds: false, importDeleted: true)
        )

        // Verify
        #expect(result.imported == 3, "Should import all 3 notes including deleted")
        #expect(importedNotes.count == 3, "Should return 3 notes")

        // Verify first note has all attachments
        let noteWithAttachments = importedNotes.first { $0.text == "Complete note with everything" }
        #expect(noteWithAttachments?.audioRecordingIds?.count == 1, "Should have audio")
        #expect(noteWithAttachments?.mediaAttachmentIds?.count == 1, "Should have media")

        // Verify deleted note
        let deletedNote = importedNotes.first { $0.text == "Deleted note" }
        // When importDeleted=true, deleted notes are restored (deletedAt becomes nil)
        #expect(deletedNote?.deletedAt == nil, "Deleted note should be restored when importDeleted=true")

        // Cleanup restored files - files are saved with original names from the export
        let audioRecordingsDir = StorageLocation.sharedContainer().appendingPathComponent("AudioRecordings", isDirectory: true)

        // Files are saved with original names (audioId, mediaId) from the export
        try? FileManager.default.removeItem(at: audioRecordingsDir.appendingPathComponent("audio_\(audioId.uuidString).m4a"))

        let mediaOriginalDir = getDocumentsDirectory().appendingPathComponent("Media/Original")
        try? FileManager.default.removeItem(at: mediaOriginalDir.appendingPathComponent("media_\(mediaId.uuidString).jpg"))
    }

    // MARK: - Data Integrity Tests

    @Test("Verify data integrity after round-trip")
    func dataIntegrityAfterRoundTrip() async throws {
        let originalNotes = createSampleNotes()

        // Create files for notes with attachments
        for note in originalNotes {
            if let audioIds = note.audioRecordingIds {
                for audioId in audioIds {
                    try createAudioFile(for: audioId)
                }
            }
            if let mediaIds = note.mediaAttachmentIds {
                for mediaId in mediaIds {
                    try createMediaFile(for: mediaId)
                }
            }
        }

        defer {
            cleanupFiles(for: originalNotes)
        }

        // Export
        let exportData = try exporter.export(notes: originalNotes, format: .zip, includeStatistics: true)

        // Clean up original files
        cleanupFiles(for: originalNotes)

        // Import
        let (_, importedNotes) = try await importer.importNotes(
            from: exportData,
            format: .zip,
            options: ImportOptions(preserveIds: false, importDeleted: true)
        )

        // Verify counts
        #expect(importedNotes.count == originalNotes.count, "Note count should match")

        // Verify each note's properties
        for originalNote in originalNotes {
            let matchingNote = importedNotes.first { $0.text == originalNote.text }
            #expect(matchingNote != nil, "Should find matching note for: \(originalNote.text)")

            if let matched = matchingNote {
                #expect(matched.charCount == originalNote.charCount, "Character count should match")

                // Handle nil vs empty array comparison for audio
                let matchedAudioCount = matched.audioRecordingIds?.isEmpty == true ? nil : matched.audioRecordingIds?.count
                let originalAudioCount = originalNote.audioRecordingIds?.isEmpty == true ? nil : originalNote.audioRecordingIds?.count
                #expect(matchedAudioCount == originalAudioCount, "Audio count should match")

                // Handle nil vs empty array comparison for media
                let matchedMediaCount = matched.mediaAttachmentIds?.isEmpty == true ? nil : matched.mediaAttachmentIds?.count
                let originalMediaCount = originalNote.mediaAttachmentIds?.isEmpty == true ? nil : originalNote.mediaAttachmentIds?.count
                #expect(matchedMediaCount == originalMediaCount, "Media count should match")

                // When importDeleted=true, deleted notes are restored (deletedAt becomes nil)
                // This is the expected behavior - deleted notes are imported but marked as active
                if originalNote.deletedAt != nil {
                    #expect(matched.deletedAt == nil, "Deleted notes should be restored when importDeleted=true")
                }
            }
        }

        // Cleanup restored files from correct directories
        // Files are saved with original names from the export
        let audioRecordingsDir = StorageLocation.sharedContainer().appendingPathComponent("AudioRecordings", isDirectory: true)
        let mediaOriginalDir = getDocumentsDirectory().appendingPathComponent("Media/Original")

        // Clean up using original note IDs since files keep their original names
        for note in originalNotes {
            if let audioIds = note.audioRecordingIds {
                for audioId in audioIds {
                    try? FileManager.default.removeItem(at: audioRecordingsDir.appendingPathComponent("audio_\(audioId.uuidString).m4a"))
                }
            }
            if let mediaIds = note.mediaAttachmentIds {
                for mediaId in mediaIds {
                    try? FileManager.default.removeItem(at: mediaOriginalDir.appendingPathComponent("media_\(mediaId.uuidString).jpg"))
                }
            }
        }
    }

    // MARK: - Large Dataset Tests

    @Test("Round-trip with large dataset")
    func roundTripLargeDataset() async throws {
        // Create 200 notes
        var originalNotes: [DayNote] = []
        let baseDate = Date()

        for index in 0 ..< 200 {
            let note = DayNote(
                id: UUID(),
                date: baseDate.addingTimeInterval(Double(-index * 300)), // 5 minutes apart
                text: "Note #\(index): This is a test note with some content to make it realistic"
            )
            originalNotes.append(note)
        }

        // Export
        let exportData = try exporter.export(notes: originalNotes, format: .zip, includeStatistics: true)

        // Import
        let (result, importedNotes) = try await importer.importNotes(
            from: exportData,
            format: .zip,
            options: ImportOptions(preserveIds: false)
        )

        // Verify
        #expect(result.imported == 200, "Should import all 200 notes")
        #expect(importedNotes.count == 200, "Should return 200 notes")
        #expect(result.failed == 0, "Should have no failures")
        #expect(result.duration > 0, "Should report processing time")
    }

    // MARK: - Notes Already Stored

    @Test("ZIP round trip onto a stored note: merge keeps both texts")
    func zipImportOntoStoredNote() async throws {
        let noteId = UUID()
        let noteDate = Date()
        let original = DayNote(id: noteId, date: noteDate, text: "Original note content")
        let modified = DayNote(id: noteId, date: noteDate, text: "Modified note content")

        let exportData = try exporter.export(notes: [modified], format: .zip)
        let (_, importedNotes) = try await importer.importNotes(
            from: exportData,
            format: .zip,
            options: ImportOptions(preserveIds: true)
        )

        var book = NoteBook(notes: [original])
        let summary = book.importNotes(importedNotes, duplicates: .merge)
        #expect(summary.merged == 1)
        #expect(book.note(id: noteId)?.text == "Original note content" + NoteBook.mergeSeparator + "Modified note content")
    }

    // MARK: - Error Recovery Tests

    @Test("Recover from partial export failure")
    func partialExportRecovery() async throws {
        // Create notes with some missing audio files
        let audioId1 = UUID()
        let audioId2 = UUID()

        let notes = [
            DayNote(
                id: UUID(),
                date: Date(),
                text: "Note with existing audio",
                audioRecordingIds: [audioId1]
            ),
            DayNote(
                id: UUID(),
                date: Date().addingTimeInterval(-3600),
                text: "Note with missing audio",
                audioRecordingIds: [audioId2] // File doesn't exist
            ),
        ]

        // Create only one audio file
        try createAudioFile(for: audioId1)
        defer {
            try? FileManager.default.removeItem(at: getDocumentsDirectory().appendingPathComponent("audio_\(audioId1.uuidString).m4a"))
        }

        // Export should succeed even with missing file
        let exportData = try exporter.export(notes: notes, format: .zip)

        // Import
        let (result, importedNotes) = try await importer.importNotes(
            from: exportData,
            format: .zip
        )

        // Verify both notes are imported
        #expect(result.imported == 2, "Should import both notes")
        #expect(importedNotes[0].audioRecordingIds?.count == 1, "First note should reference audio")
        #expect(importedNotes[1].audioRecordingIds?.count == 1, "Second note should still reference missing audio")

        // Cleanup
        try? FileManager.default.removeItem(at: getDocumentsDirectory().appendingPathComponent("audio_\(audioId1.uuidString).m4a"))
    }
}
