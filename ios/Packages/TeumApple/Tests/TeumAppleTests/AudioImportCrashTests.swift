@testable import TeumCore
@testable import TeumApple
import Foundation
import Testing

@MainActor
struct AudioImportCrashTests {
    let mockZipArchiver = MockZipArchiver()
    let exporter: NoteExporter
    let importer: NoteImporter

    init() {
        exporter = NoteExporter(
            logger: nil,
            zipArchiver: mockZipArchiver,
            audioMetadataService: MockAudioMetadataService(),
            mediaManager: nil
        )
        importer = NoteImporter(zipArchiver: mockZipArchiver)
    }

    @Test("Import ZIP with corrupted audio file should not crash")
    func importCorruptedAudioFile() async throws {
        // Create notes.json data
        let note = EnhancedExportedNote(
            id: UUID().uuidString,
            date: ISO8601DateFormatter().string(from: Date()),
            text: "Test note with audio",
            charCount: 20,
            audioRecordingIds: ["test-audio-id"],
            createdAt: ISO8601DateFormatter().string(from: Date()),
            lastModified: ISO8601DateFormatter().string(from: Date())
        )

        // Setup mock zip archiver with corrupted audio file
        let corruptedAudio = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]) // Not valid audio
        try mockZipArchiver.setupWithAudioFiles([note], audioFiles: ["corrupted.m4a": corruptedAudio])

        // Create mock ZIP data (the actual content doesn't matter since MockZipArchiver uses its internal data)
        let zipData = Data("MockZIP".utf8)

        // Should not crash when importing
        let options = ImportOptions(validateReferences: false) // Skip validation for crash test
        let result = try await importer.importNotes(
            from: zipData,
            format: .zip,
            options: options
        )

        // The import should succeed even with corrupted audio
        #expect(result.result.totalProcessed == 1)
    }

    @Test("Import ZIP with missing audio files should not crash")
    func importMissingAudioFiles() async throws {
        // Create notes.json with audio references but no actual audio files
        let note = EnhancedExportedNote(
            id: UUID().uuidString,
            date: ISO8601DateFormatter().string(from: Date()),
            text: "Test note with missing audio",
            charCount: 29,
            audioRecordingIds: ["missing-audio-1", "missing-audio-2"],
            createdAt: ISO8601DateFormatter().string(from: Date()),
            lastModified: ISO8601DateFormatter().string(from: Date())
        )

        // Setup mock zip archiver WITHOUT the audio files (empty audio files dict)
        try mockZipArchiver.setupWithAudioFiles([note], audioFiles: [:])

        // Create mock ZIP data
        let zipData = Data("MockZIP".utf8)

        // Should not crash when importing with missing audio
        let options = ImportOptions(validateReferences: false) // Skip validation for crash test
        let result = try await importer.importNotes(
            from: zipData,
            format: .zip,
            options: options
        )

        #expect(result.result.totalProcessed == 1)
    }

    @Test("Import ZIP with invalid file names should not crash")
    func importInvalidFileNames() async throws {
        // Create notes.json
        let note = EnhancedExportedNote(
            id: UUID().uuidString,
            date: ISO8601DateFormatter().string(from: Date()),
            text: "Test note",
            charCount: 9,
            audioRecordingIds: ["audio1"],
            createdAt: ISO8601DateFormatter().string(from: Date()),
            lastModified: ISO8601DateFormatter().string(from: Date())
        )

        // Setup mock zip archiver with path traversal attempt in filename
        // The sanitization in processIndividualAudioFile should handle this
        try mockZipArchiver.setupWithAudioFiles([note], audioFiles: ["../../evil.m4a": Data("fake audio".utf8)])

        // Create mock ZIP data
        let zipData = Data("MockZIP".utf8)

        // Should not crash with path traversal attempts
        let options = ImportOptions(validateReferences: false) // Skip validation for crash test
        let result = try await importer.importNotes(
            from: zipData,
            format: .zip,
            options: options
        )

        #expect(result.result.totalProcessed == 1)
    }

    @Test("Import ZIP with very large audio files should handle memory properly")
    func importLargeAudioFiles() async throws {
        // Create notes.json
        let note = EnhancedExportedNote(
            id: UUID().uuidString,
            date: Date().ISO8601Format(),
            text: "Test note with large audio",
            charCount: 26,
            audioRecordingIds: ["large-audio"],
            transcriptionStatus: nil,
            mediaAttachmentIds: nil,
            deletedAt: nil,
            createdAt: Date().ISO8601Format(),
            lastModified: Date().ISO8601Format(),
            tags: nil,
            links: nil,
            location: nil
        )

        // Setup mock zip archiver with large file (but not actually 50MB for test speed)
        let largeData = Data(repeating: 0, count: 1_000_000) // 1MB for testing
        try mockZipArchiver.setupWithAudioFiles([note], audioFiles: ["large.m4a": largeData])

        // Create mock ZIP data
        let zipData = Data("MockZIP".utf8)

        // Should handle large files without memory issues
        let options = ImportOptions(validateReferences: false) // Skip validation for crash test
        let result = try await importer.importNotes(
            from: zipData,
            format: .zip,
            options: options
        )

        #expect(result.result.totalProcessed == 1)
        #expect(result.result.failed == 0)
    }
}
