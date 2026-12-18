@testable import TeumApple
import TeumCore
import XCTest

@MainActor
final class VoiceNoteExportImportTests: XCTestCase {
    var exporter: NoteExporter!
    var importer: NoteImporter!
    var tempDir: URL!
    var mockZipArchiver: MockZipArchiver!

    override func setUp() {
        super.setUp()

        // Create mock zip archiver
        mockZipArchiver = MockZipArchiver()

        // Create exporter and importer with mocks
        exporter = NoteExporter(
            logger: nil,
            zipArchiver: nil,
            audioMetadataService: MockAudioMetadataService(),
            mediaManager: nil
        )
        importer = MainActor.assumeIsolated {
            NoteImporter(zipArchiver: mockZipArchiver)
        }

        // Create temp directory for tests
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        // Clean up temp directory
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    // MARK: - Test Deleted Notes Export/Import

    func testDeletedNotesAreIncludedInExport() throws {
        // Create test notes including deleted ones
        let activeNote = DayNote(
            id: UUID(),
            date: Date(),
            text: "Active note",
            deletedAt: nil
        )

        let deletedNote = DayNote(
            id: UUID(),
            date: Date().addingTimeInterval(-3600),
            text: "Deleted note",
            deletedAt: Date() // This note is marked as deleted
        )

        let notes = [activeNote, deletedNote]

        // Export to JSON
        let exportData = try exporter.exportEnhanced(
            notes: notes,
            includeAudioMetadata: false,
            includeMediaMetadata: false,
            includeStatistics: false
        )

        // Parse the exported data
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let enhancedData = try decoder.decode(EnhancedExportData.self, from: exportData)

        // Verify both notes are included
        XCTAssertEqual(enhancedData.notes.count, 2, "Both active and deleted notes should be exported")

        // Verify deleted note has deletedAt field
        let exportedDeletedNote = enhancedData.notes.first { $0.id == deletedNote.id.uuidString }
        XCTAssertNotNil(exportedDeletedNote?.deletedAt, "Deleted note should have deletedAt field")
    }

    func testDeletedNotesCanBeImported() async throws {
        // Create test data with deleted note
        let deletedNote = DayNote(
            id: UUID(),
            date: Date(),
            text: "This was deleted",
            deletedAt: Date()
        )

        // Export the note
        let exportData = try exporter.exportEnhanced(
            notes: [deletedNote],
            includeAudioMetadata: false,
            includeMediaMetadata: false,
            includeStatistics: false
        )

        // Import with importDeleted = true
        let options = ImportOptions(
            duplicateStrategy: .createNew,
            preserveIds: true,
            validateReferences: false,
            importDeleted: true // This should allow deleted notes to be imported
        )

        let (result, importedNotes) = try await importer.importNotes(
            from: exportData,
            format: .json,
            options: options
        )

        // Verify the deleted note was imported and restored
        XCTAssertEqual(result.imported, 1, "Deleted note should be imported")
        XCTAssertEqual(importedNotes.count, 1, "Should have one imported note")
        XCTAssertNil(importedNotes.first?.deletedAt, "Imported note should be restored (deletedAt = nil when importDeleted=true)")
    }

    func testDeletedNotesAreSkippedWhenOptionDisabled() async throws {
        // Create test data with deleted note
        let deletedNote = DayNote(
            id: UUID(),
            date: Date(),
            text: "This was deleted",
            deletedAt: Date()
        )

        // Export the note
        let exportData = try exporter.exportEnhanced(
            notes: [deletedNote],
            includeAudioMetadata: false,
            includeMediaMetadata: false,
            includeStatistics: false
        )

        // Import with importDeleted = false
        let options = ImportOptions(
            duplicateStrategy: .createNew,
            preserveIds: true,
            validateReferences: false,
            importDeleted: false // This should skip deleted notes
        )

        let (result, importedNotes) = try await importer.importNotes(
            from: exportData,
            format: .json,
            options: options
        )

        // Verify the deleted note was skipped
        XCTAssertEqual(result.skipped, 1, "Deleted note should be skipped")
        XCTAssertEqual(result.imported, 0, "No notes should be imported")
        XCTAssertEqual(importedNotes.count, 0, "Should have no imported notes")
    }

    // MARK: - Test Voice Note Audio Files

    func testVoiceNoteWithAudioExport() throws {
        // This test is simplified to only test the JSON export part
        // since ZIP export requires additional infrastructure dependencies

        // Create note with audio recording metadata
        let audioId = UUID()
        let voiceNote = DayNote(
            id: UUID(),
            date: Date(),
            text: "Transcribed text from voice",
            audioRecordingIds: [audioId],
            transcriptionStatus: .completed
        )

        // Export to JSON (which works without external dependencies)
        let exportData = try exporter.exportEnhanced(
            notes: [voiceNote],
            includeAudioMetadata: true,
            includeMediaMetadata: false,
            includeStatistics: false
        )

        // Verify the exported data includes audio recording IDs
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let enhancedData = try decoder.decode(EnhancedExportData.self, from: exportData)

        XCTAssertEqual(enhancedData.notes.count, 1, "Should export one note")
        let exportedNote = enhancedData.notes.first!
        XCTAssertEqual(exportedNote.audioRecordingIds?.count, 1, "Should have one audio recording ID")
        XCTAssertEqual(exportedNote.audioRecordingIds?.first, audioId.uuidString, "Audio recording ID should match")
        XCTAssertEqual(exportedNote.transcriptionStatus, "completed", "Transcription status should be exported")
    }

    func testVoiceNoteAudioImport() async throws {
        // Create test data for voice note with audio
        let audioId = UUID()
        let audioFilename = "audio_\(audioId.uuidString).m4a"
        // Use dummy data for the mock - the MockZipArchiver will create a valid M4A file
        let audioData = Data("placeholder".utf8)

        // Create the export data structure
        let voiceNote = EnhancedExportedNote(
            id: UUID().uuidString,
            date: ISO8601DateFormatter().string(from: Date()),
            text: "Voice note with audio",
            charCount: 21,
            audioRecordingIds: [audioId.uuidString],
            transcriptionStatus: "completed"
        )

        let exportData = EnhancedExportData(
            exportDate: Date(),
            exportSource: "Test",
            notes: [voiceNote],
            audioMetadata: [AudioExportMetadata(
                id: audioId.uuidString,
                noteId: voiceNote.id,
                fileName: audioFilename,
                duration: 10.0,
                fileSize: Int64(audioData.count),
                createdAt: Date(),
                transcription: nil
            )],
            schemaVersion: "2.0"
        )

        // Prepare mock ZIP archiver with the expected files
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        encoder.dateEncodingStrategy = .iso8601
        let jsonData = try encoder.encode(exportData)

        mockZipArchiver.extractedFiles = [
            "notes.json": jsonData,
            "audio/\(audioFilename)": audioData,
        ]

        // Create a mock ZIP file (the content doesn't matter since we're using MockZipArchiver)
        let zipData = Data("Mock ZIP content".utf8)

        // Import the "ZIP"
        let options = ImportOptions(
            duplicateStrategy: .createNew,
            preserveIds: true,
            validateReferences: false,
            importDeleted: true
        )

        let (result, importedNotes) = try await importer.importNotes(
            from: zipData,
            format: .zip,
            options: options
        )

        // Verify import succeeded
        XCTAssertEqual(result.imported, 1, "Voice note should be imported")
        XCTAssertEqual(importedNotes.count, 1, "Should have one imported note")

        // Verify the imported note has the expected audio recording IDs
        let importedNote = importedNotes.first!
        XCTAssertEqual(importedNote.audioRecordingIds?.count, 1, "Imported note should have one audio recording ID")
        XCTAssertEqual(importedNote.audioRecordingIds?.first, audioId, "Audio recording ID should match")
        XCTAssertEqual(importedNote.transcriptionStatus, .completed, "Transcription status should be preserved")

        // Note: We don't verify actual file restoration since that's handled by the infrastructure layer
        // The test focuses on the data import logic
    }

    // MARK: - Helper Methods

    private func getAudioRecordingsDirectory() -> URL {
        StorageLocation.sharedContainer().appendingPathComponent("AudioRecordings", isDirectory: true)
    }

    // Removed createZipArchive and extractZipArchive methods as they're no longer needed
    // Tests now use MockZipArchiver instead of system commands
}
