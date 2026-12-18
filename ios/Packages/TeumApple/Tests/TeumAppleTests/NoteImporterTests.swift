@testable import TeumCore
@testable import TeumApple
import Foundation
import Testing
import XCTest

// MARK: - NoteImporter Tests

@Suite("NoteImporter Tests")
@MainActor
final class NoteImporterTests {
    private var importer: NoteImporter!
    private var mockZipArchiver: MockZipArchiver!
    private var tempDirectory: URL!

    init() {
        mockZipArchiver = MockZipArchiver()
        importer = NoteImporter(zipArchiver: mockZipArchiver)
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("test_import_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    deinit {
        // Cleanup
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    // MARK: - Helper Methods

    private func createExportData(notes: [EnhancedExportedNote], includeAudio: Bool = false, includeMedia: Bool = false) throws -> Data {
        var audioMetadata: [AudioExportMetadata]?
        var mediaMetadata: [MediaExportMetadata]?

        if includeAudio {
            audioMetadata = notes.flatMap { note in
                (note.audioRecordingIds ?? []).map { audioId in
                    AudioExportMetadata(
                        id: audioId,
                        noteId: note.id,
                        fileName: "audio_\(audioId).m4a",
                        duration: 10.0,
                        fileSize: 1024,
                        createdAt: Date(),
                        transcription: nil
                    )
                }
            }
        }

        if includeMedia {
            mediaMetadata = notes.flatMap { note in
                (note.mediaAttachmentIds ?? []).map { mediaId in
                    MediaExportMetadata(
                        id: mediaId,
                        noteId: note.id,
                        fileName: "media_\(mediaId).jpg",
                        mimeType: "image/jpeg",
                        fileSize: 2048,
                        createdAt: Date(),
                        type: nil
                    )
                }
            }
        }

        let exportData = EnhancedExportData(
            exportDate: Date(),
            exportSource: "Teum",
            notes: notes,
            audioMetadata: audioMetadata,
            mediaMetadata: mediaMetadata,
            schemaVersion: "2.0"
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        return try encoder.encode(exportData)
    }

    private func createZipData(with jsonData: Data, audioFiles: [String: Data] = [:], mediaFiles: [String: Data] = [:]) throws -> Data {
        let zipDir = tempDirectory.appendingPathComponent("zip_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: zipDir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: zipDir)
        }

        // Write JSON
        let jsonURL = zipDir.appendingPathComponent("notes.json")
        try jsonData.write(to: jsonURL)

        // Write audio files
        if !audioFiles.isEmpty {
            let audioDir = zipDir.appendingPathComponent("audio")
            try FileManager.default.createDirectory(at: audioDir, withIntermediateDirectories: true)
            for (filename, data) in audioFiles {
                let fileURL = audioDir.appendingPathComponent(filename)
                try data.write(to: fileURL)
            }
        }

        // Write media files
        if !mediaFiles.isEmpty {
            let mediaDir = zipDir.appendingPathComponent("media")
            try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)
            for (filename, data) in mediaFiles {
                let fileURL = mediaDir.appendingPathComponent(filename)
                try data.write(to: fileURL)
            }
        }

        // Create the ZIP with the system zip tool
        let zipURL = tempDirectory.appendingPathComponent("export.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = tempDirectory
        process.arguments = ["-r", zipURL.lastPathComponent, zipDir.lastPathComponent]
        try process.run()
        process.waitUntilExit()

        return try Data(contentsOf: zipURL)
    }

    private func getDocumentsDirectory() -> URL {
        StorageLocation.documents()
    }

    // MARK: - Basic Import Tests

    @Test("Import empty JSON")
    func importEmptyJSON() async throws {
        let jsonData = try createExportData(notes: [])

        let (result, notes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.totalProcessed == 0, "Should process 0 notes")
        #expect(result.imported == 0, "Should import 0 notes")
        #expect(notes.isEmpty, "Should return empty notes array")
        #expect(result.errors.isEmpty, "Should have no errors")
    }

    @Test("Import simple notes from JSON")
    func importSimpleNotesFromJSON() async throws {
        let isoFormatter = ISO8601DateFormatter()
        let notes = [
            EnhancedExportedNote(
                id: UUID().uuidString,
                date: isoFormatter.string(from: Date()),
                text: "First note",
                charCount: 10,
                audioRecordingIds: nil
            ),
            EnhancedExportedNote(
                id: UUID().uuidString,
                date: isoFormatter.string(from: Date().addingTimeInterval(-3600)),
                text: "Second note",
                charCount: 11,
                audioRecordingIds: nil
            ),
        ]

        let jsonData = try createExportData(notes: notes)

        let (result, importedNotes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.totalProcessed == 2, "Should process 2 notes")
        #expect(result.imported == 2, "Should import 2 notes")
        #expect(importedNotes.count == 2, "Should return 2 notes")
        #expect(importedNotes[0].text == "First note", "First note text should match")
        #expect(importedNotes[1].text == "Second note", "Second note text should match")
    }

    // MARK: - ZIP Import Tests

    @Test("Import notes from ZIP without media")
    func importNotesFromZipWithoutMedia() async throws {
        let isoFormatter = ISO8601DateFormatter()
        let notes = [
            EnhancedExportedNote(
                id: UUID().uuidString,
                date: isoFormatter.string(from: Date()),
                text: "Note in ZIP",
                charCount: 11,
                audioRecordingIds: nil
            ),
        ]

        // Setup mock with expected ZIP content
        try mockZipArchiver.setupWithSimpleNotesJSON(notes)

        // Create a mock ZIP data (the actual content doesn't matter for the mock)
        let zipData = Data("MockZIP".utf8)

        let (result, importedNotes) = try await importer.importNotes(from: zipData, format: .zip)

        #expect(result.totalProcessed == 1, "Should process 1 note")
        #expect(result.imported == 1, "Should import 1 note")
        #expect(importedNotes[0].text == "Note in ZIP", "Note text should match")
    }

    @Test("Import notes from ZIP with audio files")
    func importNotesFromZipWithAudio() async throws {
        let isoFormatter = ISO8601DateFormatter()
        let audioId = UUID().uuidString

        let notes = [
            EnhancedExportedNote(
                id: UUID().uuidString,
                date: isoFormatter.string(from: Date()),
                text: "Note with audio",
                charCount: 15,
                audioRecordingIds: [audioId]
            ),
        ]

        // Setup mock with audio files
        let audioFiles = ["audio_\(audioId).m4a": Data("Audio content".utf8)]
        try mockZipArchiver.setupWithAudioFiles(notes, audioFiles: audioFiles)

        // Create a mock ZIP data (the actual content doesn't matter for the mock)
        let zipData = Data("MockZIP".utf8)

        let (result, importedNotes) = try await importer.importNotes(from: zipData, format: .zip)

        #expect(result.totalProcessed == 1, "Should process 1 note")
        #expect(result.imported == 1, "Should import 1 note")
        #expect(importedNotes[0].audioRecordingIds?.count == 1, "Should have 1 audio ID")
    }

    @Test("Import notes from ZIP with media files")
    func importNotesFromZipWithMedia() async throws {
        let isoFormatter = ISO8601DateFormatter()
        let mediaId = UUID().uuidString

        let notes = [
            EnhancedExportedNote(
                id: UUID().uuidString,
                date: isoFormatter.string(from: Date()),
                text: "Note with media",
                charCount: 15,
                audioRecordingIds: nil,
                mediaAttachmentIds: [mediaId]
            ),
        ]

        // Setup mock with media files
        let mediaFiles = ["media_\(mediaId).jpg": Data("Image content".utf8)]
        try mockZipArchiver.setupWithMediaFiles(notes, mediaFiles: mediaFiles)

        // Create a mock ZIP data (the actual content doesn't matter for the mock)
        let zipData = Data("MockZIP".utf8)

        let (result, importedNotes) = try await importer.importNotes(from: zipData, format: .zip)

        #expect(result.totalProcessed == 1, "Should process 1 note")
        #expect(result.imported == 1, "Should import 1 note")
        #expect(importedNotes[0].mediaAttachmentIds?.count == 1, "Should have 1 media ID")
    }

    @Test("Import notes from ZIP with mixed content")
    // swiftlint:disable:next function_body_length
    func importNotesFromZipWithMixedContent() async throws {
        let isoFormatter = ISO8601DateFormatter()
        let audioId1 = UUID().uuidString
        let audioId2 = UUID().uuidString
        let mediaId1 = UUID().uuidString

        let notes = [
            EnhancedExportedNote(
                id: UUID().uuidString,
                date: isoFormatter.string(from: Date()),
                text: "Note with everything",
                charCount: 20,
                audioRecordingIds: [audioId1, audioId2],
                mediaAttachmentIds: [mediaId1]
            ),
            EnhancedExportedNote(
                id: UUID().uuidString,
                date: isoFormatter.string(from: Date().addingTimeInterval(-3600)),
                text: "Plain note",
                charCount: 10,
                audioRecordingIds: nil
            ),
        ]

        // Setup mock with mixed content
        let exportData = EnhancedExportData(
            exportDate: Date(),
            exportSource: "Test",
            notes: notes,
            audioMetadata: [
                AudioExportMetadata(
                    id: audioId1,
                    noteId: notes[0].id,
                    fileName: "audio_\(audioId1).m4a",
                    duration: 10.0,
                    fileSize: 7,
                    createdAt: Date(),
                    transcription: nil
                ),
                AudioExportMetadata(
                    id: audioId2,
                    noteId: notes[0].id,
                    fileName: "audio_\(audioId2).m4a",
                    duration: 10.0,
                    fileSize: 7,
                    createdAt: Date(),
                    transcription: nil
                ),
            ],
            mediaMetadata: [
                MediaExportMetadata(
                    id: mediaId1,
                    noteId: notes[0].id,
                    fileName: "media_\(mediaId1).jpg",
                    mimeType: "image/jpeg",
                    fileSize: 5,
                    createdAt: Date(),
                    type: nil
                ),
            ],
            schemaVersion: "2.0"
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        encoder.dateEncodingStrategy = .iso8601
        let jsonData = try encoder.encode(exportData)

        mockZipArchiver.extractedFiles = [
            "notes.json": jsonData,
            "audio/audio_\(audioId1).m4a": Data("Audio 1".utf8),
            "audio/audio_\(audioId2).m4a": Data("Audio 2".utf8),
            "media/media_\(mediaId1).jpg": Data("Image".utf8),
        ]

        // Create a mock ZIP data (the actual content doesn't matter for the mock)
        let zipData = Data("MockZIP".utf8)

        let (result, importedNotes) = try await importer.importNotes(from: zipData, format: .zip)

        #expect(result.totalProcessed == 2, "Should process 2 notes")
        #expect(result.imported == 2, "Should import 2 notes")
        #expect(importedNotes[0].audioRecordingIds?.count == 2, "First note should have 2 audio IDs")
        #expect(importedNotes[0].mediaAttachmentIds?.count == 1, "First note should have 1 media ID")
        #expect(importedNotes[1].audioRecordingIds == nil || importedNotes[1].audioRecordingIds?.isEmpty == true, "Second note should have no audio")
    }

    // MARK: - Notes Already Stored

    @Test("A note already stored is decided once, by the duplicate strategy, when saved")
    func storedNoteIsDecidedByDuplicateStrategy() async throws {
        let isoFormatter = ISO8601DateFormatter()
        let noteId = UUID()
        let existing = DayNote(id: noteId, date: Date(), text: "Existing note")

        let jsonData = try createExportData(notes: [
            EnhancedExportedNote(
                id: noteId.uuidString,
                date: isoFormatter.string(from: Date()),
                text: "Imported note with same ID",
                charCount: 26,
                audioRecordingIds: nil
            ),
        ])

        // The importer only reads the file: it returns the note whatever is stored.
        let (_, importedNotes) = try await importer.importNotes(from: jsonData, format: .json, options: ImportOptions(preserveIds: true))
        #expect(importedNotes.map(\.id) == [noteId])

        var kept = NoteBook(notes: [existing])
        #expect(kept.importNotes(importedNotes, duplicates: .skip).skipped == 1)
        #expect(kept.note(id: noteId)?.text == "Existing note")

        var replaced = NoteBook(notes: [existing])
        #expect(replaced.importNotes(importedNotes, duplicates: .replace).replaced == 1)
        #expect(replaced.note(id: noteId)?.text == "Imported note with same ID")
    }

    // MARK: - Deleted Notes Tests

    @Test("Import deleted notes with option enabled")
    func importDeletedNotesEnabled() async throws {
        let isoFormatter = ISO8601DateFormatter()
        let deletedDate = Date().addingTimeInterval(-3600)

        let notes = [
            EnhancedExportedNote(
                id: UUID().uuidString,
                date: isoFormatter.string(from: Date()),
                text: "Active note",
                charCount: 11,
                audioRecordingIds: nil
            ),
            EnhancedExportedNote(
                id: UUID().uuidString,
                date: isoFormatter.string(from: Date()),
                text: "Deleted note",
                charCount: 12,
                audioRecordingIds: nil,
                deletedAt: isoFormatter.string(from: deletedDate)
            ),
        ]

        let jsonData = try createExportData(notes: notes)
        let options = ImportOptions(importDeleted: true)

        let (result, importedNotes) = try await importer.importNotes(
            from: jsonData,
            format: .json,
            options: options
        )

        #expect(result.totalProcessed == 2, "Should process 2 notes")
        #expect(result.imported == 2, "Should import both notes")
        #expect(importedNotes[1].deletedAt == nil, "Deleted note should be restored as active")
    }

    @Test("Import deleted notes with option disabled")
    func importDeletedNotesDisabled() async throws {
        let isoFormatter = ISO8601DateFormatter()
        let deletedDate = Date().addingTimeInterval(-3600)

        let notes = [
            EnhancedExportedNote(
                id: UUID().uuidString,
                date: isoFormatter.string(from: Date()),
                text: "Active note",
                charCount: 11,
                audioRecordingIds: nil
            ),
            EnhancedExportedNote(
                id: UUID().uuidString,
                date: isoFormatter.string(from: Date()),
                text: "Deleted note",
                charCount: 12,
                audioRecordingIds: nil,
                deletedAt: isoFormatter.string(from: deletedDate)
            ),
        ]

        let jsonData = try createExportData(notes: notes)
        let options = ImportOptions(importDeleted: false)

        let (result, importedNotes) = try await importer.importNotes(
            from: jsonData,
            format: .json,
            options: options
        )

        #expect(result.totalProcessed == 2, "Should process 2 notes")
        #expect(result.imported == 1, "Should import only active note")
        #expect(result.skipped == 1, "Should skip deleted note")
        #expect(importedNotes.count == 1, "Should return only 1 note")
    }

    // MARK: - Edge Cases

    @Test("Import corrupted JSON")
    func importCorruptedJSON() async throws {
        let corruptedData = Data("{ invalid json }".utf8)

        do {
            _ = try await importer.importNotes(from: corruptedData, format: .json)
            Issue.record("Should throw error for corrupted JSON")
        } catch {
            #expect(error is TeumCore.ImportError, "Should throw ImportError")
        }
    }

    @Test("Import ZIP without notes.json")
    func importZipWithoutNotesJson() async throws {
        // Create ZIP without notes.json
        let zipDir = tempDirectory.appendingPathComponent("empty_zip")
        try FileManager.default.createDirectory(at: zipDir, withIntermediateDirectories: true)

        let dummyFile = zipDir.appendingPathComponent("dummy.txt")
        try Data("dummy".utf8).write(to: dummyFile)

        let zipURL = tempDirectory.appendingPathComponent("invalid.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = tempDirectory
        process.arguments = ["-r", zipURL.lastPathComponent, zipDir.lastPathComponent]
        try process.run()
        process.waitUntilExit()

        let zipData = try Data(contentsOf: zipURL)

        do {
            _ = try await importer.importNotes(from: zipData, format: .zip)
            Issue.record("Should throw error for ZIP without notes.json")
        } catch {
            #expect(error is TeumCore.ImportError, "Should throw ImportError")
        }

        try? FileManager.default.removeItem(at: zipDir)
    }

    @Test("Import large dataset")
    func importLargeDataset() async throws {
        let isoFormatter = ISO8601DateFormatter()
        var notes: [EnhancedExportedNote] = []

        // Create 500 notes
        for index in 0 ..< 500 {
            notes.append(EnhancedExportedNote(
                id: UUID().uuidString,
                date: isoFormatter.string(from: Date().addingTimeInterval(Double(-index * 60))),
                text: "Note #\(index) with some content",
                charCount: 25,
                audioRecordingIds: nil
            ))
        }

        let jsonData = try createExportData(notes: notes)

        let (result, importedNotes) = try await importer.importNotes(from: jsonData, format: .json)

        #expect(result.totalProcessed == 500, "Should process all 500 notes")
        #expect(result.imported == 500, "Should import all 500 notes")
        #expect(importedNotes.count == 500, "Should return 500 notes")
        #expect(result.duration > 0, "Should report duration")
    }
}
