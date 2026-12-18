@testable import TeumCore
import Foundation
import Testing

@Suite("ImportData Model Tests")
struct ImportDataModelTests {
    @Test("ImportData initialization with all fields")
    func importDataFullInit() {
        let timestamp = Date()
        let metadata = ImportMetadata(
            exportSource: "Mono App",
            exportVersion: "1.0.0",
            totalNotes: 2,
            hasAudioContent: true,
            hasMediaContent: true,
            hasLinks: true,
            hasTags: true
        )

        let notes = [
            ImportableNote(
                id: "note-1",
                date: "2025-01-01",
                text: "First note",
                charCount: 10,
                audioRecordingIds: ["audio-1"],
                transcriptionStatus: "completed",
                mediaAttachmentIds: ["media-1"],
                deletedAt: nil,
                tags: ["personal"],
                links: ["https://example.com"]
            ),
            ImportableNote(
                id: "note-2",
                date: "2025-01-02",
                text: "Second note",
                charCount: 11,
                audioRecordingIds: nil
            ),
        ]

        let importData = ImportData(
            version: "2.0",
            timestamp: timestamp,
            notes: notes,
            metadata: metadata
        )

        #expect(importData.version == "2.0")
        #expect(importData.timestamp == timestamp)
        #expect(importData.notes.count == 2)
        #expect(importData.metadata != nil)
        #expect(importData.metadata?.exportSource == "Mono App")
    }

    @Test("ImportData minimal initialization")
    func importDataMinimalInit() {
        let importData = ImportData(
            version: "2.0",
            timestamp: Date(),
            notes: [],
            metadata: nil
        )

        #expect(importData.version == "2.0")
        #expect(importData.notes.isEmpty)
        #expect(importData.metadata == nil)
    }

    @Test("ImportData Codable")
    func importDataCodable() throws {
        let original = ImportData(
            version: "2.0",
            timestamp: Date(),
            notes: [
                ImportableNote(
                    id: "note-1",
                    date: "2025-01-01",
                    text: "Test note",
                    charCount: 9,
                    audioRecordingIds: nil
                ),
            ],
            metadata: ImportMetadata(
                exportSource: "Test",
                exportVersion: "1.0",
                totalNotes: 1,
                hasAudioContent: false,
                hasMediaContent: false
            )
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(original)

        let decoder = JSONDecoder()
        let decoded = try decoder.decode(ImportData.self, from: data)

        #expect(decoded.version == original.version)
        #expect(decoded.notes.count == original.notes.count)
        #expect(decoded.metadata?.exportSource == original.metadata?.exportSource)
    }

    @Test("ImportableNote initialization with all fields")
    func importableNoteFullInit() {
        let note = ImportableNote(
            id: "note-123",
            date: "2025-01-01T12:00:00Z",
            text: "This is a test note",
            charCount: 19,
            audioRecordingIds: ["audio-1", "audio-2"],
            transcriptionStatus: "completed",
            mediaAttachmentIds: ["media-1"],
            deletedAt: "2025-01-02T00:00:00Z",
            tags: ["work", "important"],
            links: ["https://example.com", "https://test.com"]
        )

        #expect(note.id == "note-123")
        #expect(note.date == "2025-01-01T12:00:00Z")
        #expect(note.text == "This is a test note")
        #expect(note.charCount == 19)
        #expect(note.audioRecordingIds?.count == 2)
        #expect(note.transcriptionStatus == "completed")
        #expect(note.mediaAttachmentIds?.count == 1)
        #expect(note.deletedAt == "2025-01-02T00:00:00Z")
        #expect(note.tags?.count == 2)
        #expect(note.links?.count == 2)
    }

    @Test("ImportableNote minimal initialization")
    func importableNoteMinimalInit() {
        let note = ImportableNote(
            id: "note-456",
            date: "2025-01-01",
            text: "Minimal note",
            charCount: 12,
            audioRecordingIds: nil,
            transcriptionStatus: nil,
            mediaAttachmentIds: nil,
            deletedAt: nil,
            tags: nil,
            links: nil
        )

        #expect(note.id == "note-456")
        #expect(note.date == "2025-01-01")
        #expect(note.text == "Minimal note")
        #expect(note.charCount == 12)
        #expect(note.audioRecordingIds == nil)
        #expect(note.transcriptionStatus == nil)
        #expect(note.mediaAttachmentIds == nil)
        #expect(note.deletedAt == nil)
        #expect(note.tags == nil)
        #expect(note.links == nil)
    }

    @Test("ImportMetadata initialization and properties")
    func importMetadata() {
        let metadata = ImportMetadata(
            exportSource: "Mono iOS",
            exportVersion: "2.1.0",
            totalNotes: 150,
            hasAudioContent: true,
            hasMediaContent: false,
            hasLinks: true,
            hasTags: false
        )

        #expect(metadata.exportSource == "Mono iOS")
        #expect(metadata.exportVersion == "2.1.0")
        #expect(metadata.totalNotes == 150)
        #expect(metadata.hasAudioContent == true)
        #expect(metadata.hasMediaContent == false)
        #expect(metadata.hasLinks == true)
        #expect(metadata.hasTags == false)
    }

    @Test("ImportOptions with all strategies")
    func importOptionsAllStrategies() {
        let options = ImportOptions(
            duplicateStrategy: .merge,
            preserveIds: true,
            validateReferences: false,
            importDeleted: true
        )

        #expect(options.duplicateStrategy == .merge)
        #expect(options.preserveIds == true)
        #expect(options.validateReferences == false)
        #expect(options.importDeleted == true)
    }

    @Test("ImportOptions default values")
    func importOptionsDefaults() {
        let options = ImportOptions()

        #expect(options.duplicateStrategy == .skip)
        #expect(options.importDeleted == false)
        #expect(options.validateReferences == true)
        #expect(options.preserveIds == true)
    }

    @Test("ImportOptions duplicate strategies")
    func duplicateStrategies() {
        let strategies: [ImportOptions.DuplicateStrategy] = [.skip, .replace, .merge]

        for strategy in strategies {
            let options = ImportOptions(duplicateStrategy: strategy)
            #expect(options.duplicateStrategy == strategy)
        }
    }

    @Test("ImportFormat properties")
    func importFormatProperties() {
        struct FormatTestCase {
            let format: ImportFormat
            let expectedExtension: String
            let expectedMimeType: String
        }

        let formats = [
            FormatTestCase(format: .json, expectedExtension: "json", expectedMimeType: "application/json"),
            FormatTestCase(format: .csv, expectedExtension: "csv", expectedMimeType: "text/csv"),
            FormatTestCase(format: .markdown, expectedExtension: "md", expectedMimeType: "text/markdown"),
            FormatTestCase(format: .githubBackup, expectedExtension: "json", expectedMimeType: "application/json"),
            FormatTestCase(format: .zip, expectedExtension: "zip", expectedMimeType: "application/zip"),
        ]

        for testCase in formats {
            #expect(testCase.format.fileExtension == testCase.expectedExtension)
            #expect(testCase.format.mimeType == testCase.expectedMimeType)
        }
    }

    @Test("ImportFormat all cases")
    func importFormatAllCases() {
        let allFormats = ImportFormat.allCases
        #expect(allFormats.count == 5)
        #expect(allFormats.contains(.json))
        #expect(allFormats.contains(.csv))
        #expect(allFormats.contains(.markdown))
        #expect(allFormats.contains(.githubBackup))
        #expect(allFormats.contains(.zip))
    }
}
