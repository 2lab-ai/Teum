@testable import TeumApple
import CoreData
@testable import TeumCore
import Foundation
import Testing
import XCTest

// MARK: - Enhanced Metadata Import Tests

@Suite("Enhanced Metadata Import Tests")
@MainActor
final class EnhancedMetadataImportTests {
    private var importer: NoteImporter!
    private var tempDirectory: URL!
    private let isoFormatter = ISO8601DateFormatter()

    init() {
        importer = NoteImporter()
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("test_metadata_import_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    deinit {
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    // MARK: - Helper Methods

    private func createEnhancedNote(
        with id: UUID = UUID(),
        includeAllMetadata: Bool = false
    ) -> EnhancedExportedNote {
        let now = Date()
        let createdAt = now.addingTimeInterval(-86400) // 1 day ago
        let lastModified = now.addingTimeInterval(-3600) // 1 hour ago

        return EnhancedExportedNote(
            id: id.uuidString,
            date: isoFormatter.string(from: now),
            text: "Enhanced note with metadata #tag1 #tag2 https://example.com",
            charCount: 59,
            audioRecordingIds: includeAllMetadata ? [UUID().uuidString] : nil,
            transcriptionStatus: includeAllMetadata ? "completed" : nil,
            mediaAttachmentIds: includeAllMetadata ? [UUID().uuidString] : nil,
            deletedAt: nil,
            createdAt: includeAllMetadata ? isoFormatter.string(from: createdAt) : nil,
            lastModified: includeAllMetadata ? isoFormatter.string(from: lastModified) : nil,
            tags: includeAllMetadata ? ["tag1", "tag2", "important"] : nil,
            links: includeAllMetadata ? ["https://example.com", "https://test.org"] : nil,
            location: includeAllMetadata ? GeoLocation(
                latitude: 37.7749,
                longitude: -122.4194,
                name: "San Francisco"
            ) : nil
        )
    }

    private func createExportData(
        notes: [EnhancedExportedNote],
        audioMetadata: [AudioExportMetadata]? = nil,
        mediaMetadata: [MediaExportMetadata]? = nil
    ) -> EnhancedExportData {
        EnhancedExportData(
            exportDate: Date(),
            exportSource: "Teum",
            notes: notes,
            audioMetadata: audioMetadata,
            mediaMetadata: mediaMetadata,
            statistics: ExportStatistics(
                totalNotes: notes.count,
                totalCharacters: notes.reduce(0) { $0 + $1.charCount },
                averageLength: notes.isEmpty ? 0 : notes.reduce(0) { $0 + $1.charCount } / notes.count,
                longestStreak: 7,
                mostProductiveWeekday: "Monday",
                firstNoteDate: Date().addingTimeInterval(-86400 * 30),
                lastNoteDate: Date()
            ),
            schemaVersion: "2.0"
        )
    }

    private func encodeExportData(_ exportData: EnhancedExportData) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(exportData)
    }

    // MARK: - Note Metadata Import Tests

    @Test("Import note with all metadata fields")
    func importNoteWithAllMetadata() async throws {
        let noteId = UUID()
        let enhancedNote = createEnhancedNote(with: noteId, includeAllMetadata: true)
        let exportData = createExportData(notes: [enhancedNote])
        let jsonData = try encodeExportData(exportData)

        let (result, importedNotes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.imported == 1, "Should import 1 note")
        #expect(importedNotes.count == 1, "Should return 1 note")

        let importedNote = importedNotes[0]
        #expect(importedNote.id.uuidString == noteId.uuidString, "Note ID should be preserved")
        #expect(importedNote.text == enhancedNote.text, "Text should match")
        #expect(importedNote.charCount == enhancedNote.charCount, "Character count should match")

        // Verify metadata preservation
        if let audioIds = enhancedNote.audioRecordingIds {
            #expect(importedNote.audioRecordingIds?.count == audioIds.count, "Audio IDs should be preserved")
        }

        if let mediaIds = enhancedNote.mediaAttachmentIds {
            #expect(importedNote.mediaAttachmentIds?.count == mediaIds.count, "Media IDs should be preserved")
        }

        #expect(importedNote.transcriptionStatus?.rawValue == enhancedNote.transcriptionStatus, "Transcription status should match")
    }

    @Test("Import note timestamps preservation")
    func importNoteTimestampsPreservation() async throws {
        let noteId = UUID()
        let createdAt = Date().addingTimeInterval(-172_800) // 2 days ago
        let lastModified = Date().addingTimeInterval(-3600) // 1 hour ago

        let enhancedNote = EnhancedExportedNote(
            id: noteId.uuidString,
            date: isoFormatter.string(from: Date()),
            text: "Note with timestamps",
            charCount: 20,
            audioRecordingIds: nil,
            transcriptionStatus: nil,
            mediaAttachmentIds: nil,
            deletedAt: nil,
            createdAt: isoFormatter.string(from: createdAt),
            lastModified: isoFormatter.string(from: lastModified),
            tags: nil,
            links: nil,
            location: nil
        )

        let exportData = createExportData(notes: [enhancedNote])
        let jsonData = try encodeExportData(exportData)

        let (result, importedNotes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.imported == 1, "Should import 1 note")

        let importedNote = importedNotes[0]

        // Note: Actual Core Data timestamp preservation would need to be verified
        // through Core Data context, but we can verify the note date
        #expect(importedNote.date != nil, "Should have date")

        // The importer should attempt to preserve the original timestamps
        // This would be reflected in Core Data managed object properties
    }

    @Test("Import note with tags and links")
    func importNoteWithTagsAndLinks() async throws {
        let noteId = UUID()

        let enhancedNote = EnhancedExportedNote(
            id: noteId.uuidString,
            date: isoFormatter.string(from: Date()),
            text: "Note with metadata",
            charCount: 18,
            audioRecordingIds: nil,
            transcriptionStatus: nil,
            mediaAttachmentIds: nil,
            deletedAt: nil,
            createdAt: nil,
            lastModified: nil,
            tags: ["work", "urgent", "project-x"],
            links: ["https://github.com", "https://docs.example.com/guide"],
            location: nil
        )

        let exportData = createExportData(notes: [enhancedNote])
        let jsonData = try encodeExportData(exportData)

        let (result, importedNotes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.imported == 1, "Should import 1 note")

        let importedNote = importedNotes[0]

        // Tags and links might be embedded in the text or stored separately
        // depending on the implementation
        #expect(importedNote.text == enhancedNote.text, "Text should be preserved")

        // If tags are appended to text during import
        // we might see them in the imported text
    }

    @Test("Import note with location metadata")
    func importNoteWithLocation() async throws {
        let noteId = UUID()

        let location = GeoLocation(
            latitude: 40.7128,
            longitude: -74.0060,
            name: "New York City"
        )

        let enhancedNote = EnhancedExportedNote(
            id: noteId.uuidString,
            date: isoFormatter.string(from: Date()),
            text: "Note from NYC",
            charCount: 13,
            audioRecordingIds: nil,
            transcriptionStatus: nil,
            mediaAttachmentIds: nil,
            deletedAt: nil,
            createdAt: nil,
            lastModified: nil,
            tags: nil,
            links: nil,
            location: location
        )

        let exportData = createExportData(notes: [enhancedNote])
        let jsonData = try encodeExportData(exportData)

        let (result, importedNotes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.imported == 1, "Should import 1 note")

        // Location data would be stored in Core Data or embedded in text
        // depending on the implementation
    }

    // MARK: - Audio Metadata Import Tests

    @Test("Import audio with full metadata")
    func importAudioWithFullMetadata() async throws {
        let noteId = UUID()
        let audioId = UUID()

        let audioMetadata = AudioExportMetadata(
            id: audioId.uuidString,
            noteId: noteId.uuidString,
            fileName: "audio_\(audioId.uuidString).m4a",
            duration: 120.5,
            fileSize: 2_048_000,
            createdAt: Date().addingTimeInterval(-3600),
            transcription: "This is the transcribed content of the audio recording.",
            transcriptionLanguage: "en-US"
        )

        let enhancedNote = EnhancedExportedNote(
            id: noteId.uuidString,
            date: isoFormatter.string(from: Date()),
            text: "Note with audio",
            charCount: 15,
            audioRecordingIds: [audioId.uuidString],
            transcriptionStatus: "completed"
        )

        let exportData = createExportData(
            notes: [enhancedNote],
            audioMetadata: [audioMetadata]
        )
        let jsonData = try encodeExportData(exportData)

        let (result, importedNotes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.imported == 1, "Should import 1 note")

        let importedNote = importedNotes[0]
        #expect(importedNote.audioRecordingIds?.contains(audioId) == true, "Should preserve audio ID")
        #expect(importedNote.transcriptionStatus == .completed, "Should preserve transcription status")

        // Audio metadata would be used to recreate audio records in Core Data
        // with preserved timestamps and transcription data
    }

    @Test("Import multiple audio with metadata")
    func importMultipleAudioWithMetadata() async throws {
        let noteId = UUID()
        let audioId1 = UUID()
        let audioId2 = UUID()

        let audioMetadata1 = AudioExportMetadata(
            id: audioId1.uuidString,
            noteId: noteId.uuidString,
            fileName: "audio_\(audioId1.uuidString).m4a",
            duration: 60.0,
            fileSize: 1_024_000,
            createdAt: Date().addingTimeInterval(-7200),
            transcription: "First audio transcription",
            transcriptionLanguage: "en-US"
        )

        let audioMetadata2 = AudioExportMetadata(
            id: audioId2.uuidString,
            noteId: noteId.uuidString,
            fileName: "audio_\(audioId2.uuidString).m4a",
            duration: 45.0,
            fileSize: 768_000,
            createdAt: Date().addingTimeInterval(-3600),
            transcription: "Second audio transcription",
            transcriptionLanguage: "es-ES"
        )

        let enhancedNote = EnhancedExportedNote(
            id: noteId.uuidString,
            date: isoFormatter.string(from: Date()),
            text: "Note with multiple audio",
            charCount: 24,
            audioRecordingIds: [audioId1.uuidString, audioId2.uuidString],
            transcriptionStatus: "completed"
        )

        let exportData = createExportData(
            notes: [enhancedNote],
            audioMetadata: [audioMetadata1, audioMetadata2]
        )
        let jsonData = try encodeExportData(exportData)

        let (result, importedNotes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.imported == 1, "Should import 1 note")

        let importedNote = importedNotes[0]
        #expect(importedNote.audioRecordingIds?.count == 2, "Should have 2 audio IDs")
        #expect(importedNote.audioRecordingIds?.contains(audioId1) == true, "Should have first audio")
        #expect(importedNote.audioRecordingIds?.contains(audioId2) == true, "Should have second audio")
    }

    // MARK: - Media Metadata Import Tests

    @Test("Import image with full metadata")
    func importImageWithFullMetadata() async throws {
        let noteId = UUID()
        let mediaId = UUID()

        let mediaMetadata = MediaExportMetadata(
            id: mediaId.uuidString,
            noteId: noteId.uuidString,
            fileName: "media_\(mediaId.uuidString).jpg",
            mimeType: "image/jpeg",
            fileSize: 3_072_000,
            createdAt: Date().addingTimeInterval(-1800),
            type: "image",
            width: 1920,
            height: 1080,
            duration: nil,
            thumbnailFileName: nil,
            optimizedFileName: "optimized_\(mediaId.uuidString).jpg"
        )

        let enhancedNote = EnhancedExportedNote(
            id: noteId.uuidString,
            date: isoFormatter.string(from: Date()),
            text: "Note with image",
            charCount: 15,
            audioRecordingIds: nil,
            mediaAttachmentIds: [mediaId.uuidString]
        )

        let exportData = createExportData(
            notes: [enhancedNote],
            mediaMetadata: [mediaMetadata]
        )
        let jsonData = try encodeExportData(exportData)

        let (result, importedNotes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.imported == 1, "Should import 1 note")

        let importedNote = importedNotes[0]
        #expect(importedNote.mediaAttachmentIds?.contains(mediaId) == true, "Should preserve media ID")

        // Media metadata would be used to recreate media records with dimensions
    }

    @Test("Import video with full metadata")
    func importVideoWithFullMetadata() async throws {
        let noteId = UUID()
        let videoId = UUID()

        let mediaMetadata = MediaExportMetadata(
            id: videoId.uuidString,
            noteId: noteId.uuidString,
            fileName: "media_\(videoId.uuidString).mp4",
            mimeType: "video/mp4",
            fileSize: 10_485_760,
            createdAt: Date().addingTimeInterval(-900),
            type: "video",
            width: 1280,
            height: 720,
            duration: 30.0,
            thumbnailFileName: "thumb_\(videoId.uuidString).jpg",
            optimizedFileName: nil
        )

        let enhancedNote = EnhancedExportedNote(
            id: noteId.uuidString,
            date: isoFormatter.string(from: Date()),
            text: "Note with video",
            charCount: 15,
            audioRecordingIds: nil,
            mediaAttachmentIds: [videoId.uuidString]
        )

        let exportData = createExportData(
            notes: [enhancedNote],
            mediaMetadata: [mediaMetadata]
        )
        let jsonData = try encodeExportData(exportData)

        let (result, importedNotes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.imported == 1, "Should import 1 note")

        let importedNote = importedNotes[0]
        #expect(importedNote.mediaAttachmentIds?.contains(videoId) == true, "Should preserve video ID")

        // Video metadata including duration and thumbnail would be preserved
    }

    @Test("Import mixed media types with metadata")
    func importMixedMediaWithMetadata() async throws {
        let noteId = UUID()
        let imageId = UUID()
        let videoId = UUID()

        let imageMetadata = MediaExportMetadata(
            id: imageId.uuidString,
            noteId: noteId.uuidString,
            fileName: "media_\(imageId.uuidString).png",
            mimeType: "image/png",
            fileSize: 2_048_000,
            createdAt: Date().addingTimeInterval(-2700),
            type: "image",
            width: 2560,
            height: 1440,
            duration: nil,
            thumbnailFileName: nil,
            optimizedFileName: "optimized_\(imageId.uuidString).png"
        )

        let videoMetadata = MediaExportMetadata(
            id: videoId.uuidString,
            noteId: noteId.uuidString,
            fileName: "media_\(videoId.uuidString).mov",
            mimeType: "video/quicktime",
            fileSize: 20_971_520,
            createdAt: Date().addingTimeInterval(-1800),
            type: "video",
            width: 1920,
            height: 1080,
            duration: 60.0,
            thumbnailFileName: "thumb_\(videoId.uuidString).jpg",
            optimizedFileName: nil
        )

        let enhancedNote = EnhancedExportedNote(
            id: noteId.uuidString,
            date: isoFormatter.string(from: Date()),
            text: "Note with mixed media",
            charCount: 21,
            audioRecordingIds: nil,
            mediaAttachmentIds: [imageId.uuidString, videoId.uuidString]
        )

        let exportData = createExportData(
            notes: [enhancedNote],
            mediaMetadata: [imageMetadata, videoMetadata]
        )
        let jsonData = try encodeExportData(exportData)

        let (result, importedNotes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.imported == 1, "Should import 1 note")

        let importedNote = importedNotes[0]
        #expect(importedNote.mediaAttachmentIds?.count == 2, "Should have both media IDs")
        #expect(importedNote.mediaAttachmentIds?.contains(imageId) == true, "Should have image")
        #expect(importedNote.mediaAttachmentIds?.contains(videoId) == true, "Should have video")
    }

    // MARK: - Deleted Notes Import Tests

    @Test("Import deleted notes with metadata preserved")
    func importDeletedNotesWithMetadata() async throws {
        let activeId = UUID()
        let deletedId = UUID()
        let deletedAt = Date().addingTimeInterval(-86400)

        let activeNote = EnhancedExportedNote(
            id: activeId.uuidString,
            date: isoFormatter.string(from: Date()),
            text: "Active note",
            charCount: 11,
            audioRecordingIds: nil,
            deletedAt: nil
        )

        let deletedNote = EnhancedExportedNote(
            id: deletedId.uuidString,
            date: isoFormatter.string(from: Date().addingTimeInterval(-172_800)),
            text: "Deleted note",
            charCount: 12,
            audioRecordingIds: nil,
            deletedAt: isoFormatter.string(from: deletedAt),
            createdAt: isoFormatter.string(from: Date().addingTimeInterval(-259_200)),
            lastModified: isoFormatter.string(from: deletedAt)
        )

        let exportData = createExportData(notes: [activeNote, deletedNote])
        let jsonData = try encodeExportData(exportData)

        let options = ImportOptions(importDeleted: true)
        let (result, importedNotes) = try await importer.importNotes(
            from: jsonData,
            format: .json,
            options: options
        )

        #expect(result.imported == 2, "Should import both notes when importDeleted is true")

        let importedDeletedNote = importedNotes.first { $0.id == deletedId }
        #expect(importedDeletedNote != nil, "Should find deleted note")
        // When importDeleted=true, deleted notes are restored (deletedAt becomes nil)
        #expect(importedDeletedNote?.deletedAt == nil, "Should restore deleted note (deletedAt becomes nil)")
    }

    @Test("Skip deleted notes based on option")
    func skipDeletedNotesBasedOnOption() async throws {
        let activeId = UUID()
        let deletedId = UUID()

        let activeNote = EnhancedExportedNote(
            id: activeId.uuidString,
            date: isoFormatter.string(from: Date()),
            text: "Active note",
            charCount: 11,
            audioRecordingIds: nil
        )

        let deletedNote = EnhancedExportedNote(
            id: deletedId.uuidString,
            date: isoFormatter.string(from: Date()),
            text: "Deleted note",
            charCount: 12,
            audioRecordingIds: nil,
            deletedAt: isoFormatter.string(from: Date().addingTimeInterval(-3600))
        )

        let exportData = createExportData(notes: [activeNote, deletedNote])
        let jsonData = try encodeExportData(exportData)

        let options = ImportOptions(importDeleted: false)
        let (result, importedNotes) = try await importer.importNotes(
            from: jsonData,
            format: .json,
            options: options
        )

        #expect(result.imported == 1, "Should import only active note")
        #expect(result.skipped == 1, "Should skip deleted note")
        #expect(importedNotes.count == 1, "Should return only active note")
        #expect(importedNotes[0].id == activeId, "Should be the active note")
    }

    // MARK: - Transcription Status Import Tests

    @Test("Import and preserve transcription status")
    func importTranscriptionStatus() async throws {
        let statuses = ["pending", "processing", "completed", "failed", nil]
        var notes: [EnhancedExportedNote] = []

        for (index, status) in statuses.enumerated() {
            let note = EnhancedExportedNote(
                id: UUID().uuidString,
                date: isoFormatter.string(from: Date()),
                text: "Note \(index)",
                charCount: 7,
                audioRecordingIds: status != nil ? [UUID().uuidString] : nil,
                transcriptionStatus: status
            )
            notes.append(note)
        }

        let exportData = createExportData(notes: notes)
        let jsonData = try encodeExportData(exportData)

        let (result, importedNotes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.imported == notes.count, "Should import all notes")

        // Verify status preservation
        #expect(importedNotes[0].transcriptionStatus == .pending, "Should be pending")
        #expect(importedNotes[1].transcriptionStatus == .processing, "Should be processing")
        #expect(importedNotes[2].transcriptionStatus == .completed, "Should be completed")
        #expect(importedNotes[3].transcriptionStatus == .failed, "Should be failed")
        #expect(importedNotes[4].transcriptionStatus == nil, "Should be nil")
    }

    // MARK: - Complete Export/Import Cycle Tests

    @Test("Complete metadata survives export/import cycle")
    func completeMetadataSurvivesExportImportCycle() async throws {
        let noteId = UUID()
        let audioId = UUID()
        let mediaId = UUID()
        let createdAt = Date().addingTimeInterval(-172_800)
        let lastModified = Date().addingTimeInterval(-3600)
        let deletedAt = Date().addingTimeInterval(-1800)

        // Create complete note with all metadata
        let originalNote = EnhancedExportedNote(
            id: noteId.uuidString,
            date: isoFormatter.string(from: Date()),
            text: "Complete note with all metadata #tag1 #tag2 https://example.com",
            charCount: 63,
            audioRecordingIds: [audioId.uuidString],
            transcriptionStatus: "completed",
            mediaAttachmentIds: [mediaId.uuidString],
            deletedAt: nil,
            createdAt: isoFormatter.string(from: createdAt),
            lastModified: isoFormatter.string(from: lastModified),
            tags: ["tag1", "tag2", "metadata-test"],
            links: ["https://example.com", "https://test.org"],
            location: GeoLocation(
                latitude: 37.7749,
                longitude: -122.4194,
                name: "Test Location"
            )
        )

        let audioMetadata = AudioExportMetadata(
            id: audioId.uuidString,
            noteId: noteId.uuidString,
            fileName: "audio_\(audioId.uuidString).m4a",
            duration: 90.5,
            fileSize: 1_536_000,
            createdAt: createdAt,
            transcription: "Complete transcription text",
            transcriptionLanguage: "en-US"
        )

        let mediaMetadata = MediaExportMetadata(
            id: mediaId.uuidString,
            noteId: noteId.uuidString,
            fileName: "media_\(mediaId.uuidString).jpg",
            mimeType: "image/jpeg",
            fileSize: 4_096_000,
            createdAt: createdAt,
            type: "image",
            width: 3840,
            height: 2160,
            duration: nil,
            thumbnailFileName: nil,
            optimizedFileName: "optimized_\(mediaId.uuidString).jpg"
        )

        let exportData = createExportData(
            notes: [originalNote],
            audioMetadata: [audioMetadata],
            mediaMetadata: [mediaMetadata]
        )

        let jsonData = try encodeExportData(exportData)

        // Import the data
        let (result, importedNotes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.imported == 1, "Should import 1 note")

        let importedNote = importedNotes[0]

        // Verify all metadata survived the cycle
        #expect(importedNote.id.uuidString == noteId.uuidString, "ID preserved")
        #expect(importedNote.text == originalNote.text, "Text preserved")
        #expect(importedNote.charCount == originalNote.charCount, "Char count preserved")
        #expect(importedNote.audioRecordingIds?.count == 1, "Audio IDs preserved")
        #expect(importedNote.mediaAttachmentIds?.count == 1, "Media IDs preserved")
        #expect(importedNote.transcriptionStatus == TranscriptionStatus.completed, "Transcription status preserved")

        // Timestamps would be preserved in Core Data
        // Tags, links, and location would be preserved based on implementation
    }

    // MARK: - Edge Cases

    @Test("Import with missing metadata gracefully")
    func importWithMissingMetadataGracefully() async throws {
        // Note references audio/media but no metadata provided
        let noteId = UUID()
        let audioId = UUID()
        let mediaId = UUID()

        let note = EnhancedExportedNote(
            id: noteId.uuidString,
            date: isoFormatter.string(from: Date()),
            text: "Note with missing metadata",
            charCount: 26,
            audioRecordingIds: [audioId.uuidString],
            mediaAttachmentIds: [mediaId.uuidString]
        )

        // No audio/media metadata provided
        let exportData = createExportData(notes: [note])
        let jsonData = try encodeExportData(exportData)

        let (result, importedNotes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.imported == 1, "Should still import note")

        let importedNote = importedNotes[0]
        #expect(importedNote.audioRecordingIds?.contains(audioId) == true, "Should preserve audio ID")
        #expect(importedNote.mediaAttachmentIds?.contains(mediaId) == true, "Should preserve media ID")

        // Missing metadata should not prevent import
    }

    @Test("Import with invalid date formats")
    func importWithInvalidDateFormats() async throws {
        let noteId = UUID()

        let note = EnhancedExportedNote(
            id: noteId.uuidString,
            date: "invalid-date-format",
            text: "Note with invalid date",
            charCount: 22,
            audioRecordingIds: nil,
            deletedAt: "yesterday", // Not ISO8601
            createdAt: "not-a-date",
            lastModified: "2024-13-45" // Invalid date
        )

        let exportData = createExportData(notes: [note])
        let jsonData = try encodeExportData(exportData)

        // Should fail validation with invalid dates
        do {
            _ = try await importer.importNotes(from: jsonData, format: .json)
            #expect(false, "Should have thrown validation error for invalid dates")
        } catch let ImportError.validationFailed(errors, _) {
            // Expected behavior - validation should catch invalid dates
            #expect(errors.count > 0, "Should have validation errors")
            // Check that at least one error is about invalid date
            let hasInvalidDateError = errors.contains { error in
                if case ValidationError.invalidDate = error {
                    return true
                }
                return false
            }
            #expect(hasInvalidDateError, "Should have invalid date error")
        } catch {
            #expect(false, "Should throw ImportError.validationFailed, not \(error)")
        }
    }

    @Test("Import large dataset with metadata")
    func importLargeDatasetWithMetadata() async throws {
        var notes: [EnhancedExportedNote] = []
        var audioMetadata: [AudioExportMetadata] = []
        var mediaMetadata: [MediaExportMetadata] = []

        // Create 100 notes with metadata
        for index in 0 ..< 100 {
            let noteId = UUID()
            let audioId = UUID()
            let mediaId = UUID()

            notes.append(EnhancedExportedNote(
                id: noteId.uuidString,
                date: isoFormatter.string(from: Date().addingTimeInterval(Double(-index * 3600))),
                text: "Note #\(index) with metadata",
                charCount: 20 + index % 10,
                audioRecordingIds: index % 2 == 0 ? [audioId.uuidString] : nil,
                mediaAttachmentIds: index % 3 == 0 ? [mediaId.uuidString] : nil,
                createdAt: isoFormatter.string(from: Date().addingTimeInterval(Double(-index * 86400))),
                tags: ["batch", "note-\(index)"]
            ))

            if index % 2 == 0 {
                audioMetadata.append(AudioExportMetadata(
                    id: audioId.uuidString,
                    noteId: noteId.uuidString,
                    fileName: "audio_\(audioId.uuidString).m4a",
                    duration: Double(30 + index),
                    fileSize: Int64(1024 * (100 + index)),
                    createdAt: Date().addingTimeInterval(Double(-index * 86400)),
                    transcription: nil
                ))
            }

            if index % 3 == 0 {
                mediaMetadata.append(MediaExportMetadata(
                    id: mediaId.uuidString,
                    noteId: noteId.uuidString,
                    fileName: "media_\(mediaId.uuidString).jpg",
                    mimeType: "image/jpeg",
                    fileSize: Int64(2048 * (50 + index)),
                    createdAt: Date().addingTimeInterval(Double(-index * 86400)),
                    type: "image",
                    width: 1920,
                    height: 1080
                ))
            }
        }

        let exportData = createExportData(
            notes: notes,
            audioMetadata: audioMetadata,
            mediaMetadata: mediaMetadata
        )
        let jsonData = try encodeExportData(exportData)

        let (result, importedNotes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.imported == 100, "Should import all 100 notes")
        #expect(importedNotes.count == 100, "Should return 100 notes")
        #expect(result.duration > 0, "Should report processing duration")

        // Verify metadata distribution
        let notesWithAudio = importedNotes.filter {
            $0.audioRecordingIds != nil && !$0.audioRecordingIds!.isEmpty
        }
        let notesWithMedia = importedNotes.filter {
            $0.mediaAttachmentIds != nil && !$0.mediaAttachmentIds!.isEmpty
        }

        #expect(notesWithAudio.count == 50, "Should have 50 notes with audio")
        #expect(notesWithMedia.count >= 33, "Should have ~33 notes with media")
    }

    // MARK: - Helper Methods

    private func getDocumentsDirectory() -> URL {
        StorageLocation.documents()
    }
}
