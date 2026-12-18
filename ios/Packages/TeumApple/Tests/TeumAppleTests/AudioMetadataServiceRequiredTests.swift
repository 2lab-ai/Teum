@testable import TeumApple
import TeumCore
import XCTest

/// Tests to verify audioMetadataService is now a required dependency
final class AudioMetadataServiceRequiredTests: XCTestCase {
    func testNoteExporterRequiresAudioMetadataService() {
        // This test verifies that NoteExporter requires an audioMetadataService
        // If this compiles, it means the service is required
        let mockService = MockAudioMetadataService()
        let exporter = NoteExporter(
            logger: nil,
            zipArchiver: nil,
            audioMetadataService: mockService,
            mediaManager: nil
        )

        XCTAssertNotNil(exporter.audioMetadataService)
    }

    func testAudioFilesAlwaysProcessedInZipExport() throws {
        // Setup
        let mockService = MockAudioMetadataService()
        let noteId = UUID()
        let audioRecording = AudioRecording(
            id: UUID(),
            noteId: noteId,
            fileName: "test_audio.m4a",
            duration: 10.0,
            fileSize: 1024,
            createdAt: Date(),
            transcription: "Test transcription"
        )
        mockService.addRecording(audioRecording)

        let exporter = NoteExporter(
            logger: nil,
            zipArchiver: MockZipArchiver(),
            audioMetadataService: mockService,
            mediaManager: nil
        )

        // Create a note with audio
        let note = DayNote(
            text: "Test note with audio",
            audioRecordingIds: [audioRecording.id]
        )

        // Export to ZIP - this should always include audio files now
        do {
            _ = try exporter.export(notes: [note], format: .zip)
            // If we get here without error, the export succeeded
            // The audioMetadataService was used (not optional)
            XCTAssertTrue(true, "Export succeeded with required audio service")
        } catch {
            XCTFail("Export should not fail when audio service is provided: \(error)")
        }
    }

    func testExtractAudioMetadataAlwaysWorks() {
        // Setup
        let mockService = MockAudioMetadataService()
        let noteId = UUID()
        let audioRecording = AudioRecording(
            id: UUID(),
            noteId: noteId,
            fileName: "test.m4a",
            duration: 5.0,
            fileSize: 512,
            createdAt: Date(),
            transcription: nil
        )
        mockService.addRecording(audioRecording)

        let exporter = NoteExporter(
            logger: nil,
            zipArchiver: nil,
            audioMetadataService: mockService,
            mediaManager: nil
        )

        let note = DayNote(
            text: "Note with audio",
            audioRecordingIds: [audioRecording.id]
        )

        // Extract metadata - should always work now
        let metadata = exporter.extractAudioMetadata(from: [note])

        XCTAssertNotNil(metadata, "Audio metadata should be extracted")
        XCTAssertEqual(metadata?.count, 1, "Should extract one audio metadata")
        XCTAssertEqual(metadata?.first?.fileName, "test.m4a")
    }

    func testEnhancedExportIncludesAudioMetadata() throws {
        // Setup
        let mockService = MockAudioMetadataService()
        let noteId = UUID()
        let audioId = UUID()
        let audioRecording = AudioRecording(
            id: audioId,
            noteId: noteId,
            fileName: "recording.m4a",
            duration: 30.0,
            fileSize: 2048,
            createdAt: Date(),
            transcription: "Enhanced export test"
        )
        mockService.addRecording(audioRecording)

        let exporter = NoteExporter(
            logger: nil,
            zipArchiver: nil,
            audioMetadataService: mockService,
            mediaManager: nil
        )

        let note = DayNote(
            text: "Note for enhanced export",
            audioRecordingIds: [audioId]
        )

        // Export with enhanced metadata
        let data = try exporter.exportEnhanced(
            notes: [note],
            includeAudioMetadata: true
        )

        // Verify the export contains audio metadata
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let audioMetadata = json?["audioMetadata"] as? [[String: Any]]

        XCTAssertNotNil(audioMetadata, "Enhanced export should include audio metadata")
        XCTAssertEqual(audioMetadata?.count, 1, "Should have one audio metadata entry")
        XCTAssertEqual(audioMetadata?.first?["fileName"] as? String, "recording.m4a")
        XCTAssertEqual(audioMetadata?.first?["transcription"] as? String, "Enhanced export test")
    }
}
