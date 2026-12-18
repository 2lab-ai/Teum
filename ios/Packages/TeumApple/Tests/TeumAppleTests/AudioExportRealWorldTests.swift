@testable import TeumCore
@testable import TeumApple
import Foundation
import Testing
import UniformTypeIdentifiers
import XCTest

/// Real-world integration test that verifies audio files are properly included in ZIP exports
/// This test uses actual file operations and real ZIP creation to ensure the bug is fixed
@Suite("Audio Export Real-World Integration Tests")
@MainActor
final class AudioExportRealWorldTests {
    // MARK: - Properties

    private var exporter: NoteExporter!
    private var importer: NoteImporter!
    private var tempDirectory: URL!
    private var audioDirectory: URL!
    private var exportDirectory: URL!

    // MARK: - Setup & Teardown

    init() {
        // Create real temp directories for testing
        let tempBase = FileManager.default.temporaryDirectory
        tempDirectory = tempBase.appendingPathComponent("audio_real_world_test_\(UUID().uuidString)")
        audioDirectory = tempDirectory.appendingPathComponent("AudioRecordings")
        exportDirectory = tempDirectory.appendingPathComponent("exports")

        try? FileManager.default.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: exportDirectory, withIntermediateDirectories: true)

        // Create exporter and importer with real implementations
        let audioMetadataService = RealWorldAudioMetadataService(audioDirectory: audioDirectory)
        let mediaManager = RealWorldMediaManager(mediaDirectory: tempDirectory.appendingPathComponent("Media"))
        let zipArchiver = RealWorldZipArchiver()

        exporter = NoteExporter(
            logger: nil,
            zipArchiver: zipArchiver,
            audioMetadataService: audioMetadataService,
            mediaManager: mediaManager
        )

        importer = NoteImporter(
            zipArchiver: zipArchiver
        )
    }

    deinit {
        // Clean up temp directory
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    // MARK: - Critical Test: Real ZIP Export with Audio Files

    @Test("CRITICAL: Real-world ZIP export includes audio files and can be extracted")
    // swiftlint:disable:next function_body_length
    func realWorldZipExportWithAudioFiles() async throws {
        // 1. Create multiple notes with audio recordings
        let audioId1 = UUID()
        let audioId2 = UUID()
        let audioId3 = UUID()

        let notes = [
            DayNote(
                id: UUID(),
                date: Date(),
                text: "First note with audio recording",
                audioRecordingIds: [audioId1],
                transcriptionStatus: .completed
            ),
            DayNote(
                id: UUID(),
                date: Date().addingTimeInterval(-3600),
                text: "Second note with two audio recordings",
                audioRecordingIds: [audioId2, audioId3],
                transcriptionStatus: .processing
            ),
        ]

        // 2. Create REAL audio files with actual M4A headers
        let audioFiles = [
            (id: audioId1, name: "audio_\(audioId1.uuidString).m4a", size: 50000, duration: 30.5),
            (id: audioId2, name: "audio_\(audioId2.uuidString).m4a", size: 75000, duration: 45.2),
            (id: audioId3, name: "audio_\(audioId3.uuidString).m4a", size: 100_000, duration: 60.0),
        ]

        // Create real audio files and save metadata
        let audioMetadataService = exporter.audioMetadataService as! RealWorldAudioMetadataService

        for (index, audioFile) in audioFiles.enumerated() {
            // Create a more realistic M4A file with proper structure
            let audioData = createRealisticM4AAudioData(size: audioFile.size)
            let audioURL = audioDirectory.appendingPathComponent(audioFile.name)
            try audioData.write(to: audioURL)

            // Verify file was written
            #expect(FileManager.default.fileExists(atPath: audioURL.path),
                    "Audio file should exist at: \(audioURL.path)")

            // Save metadata
            let noteIndex = index == 0 ? 0 : 1
            let recording = AudioRecording(
                id: audioFile.id,
                noteId: notes[noteIndex].id,
                fileName: audioFile.name,
                duration: audioFile.duration,
                fileSize: Int64(audioFile.size),
                createdAt: Date(),
                transcription: "Transcription for audio \(index + 1)"
            )
            audioMetadataService.saveRecording(recording)
        }

        // 3. Export to ZIP
        let zipData = try exporter.export(notes: notes, format: .zip, includeStatistics: true)

        // Verify ZIP data is not empty
        #expect(zipData.count > 1000, "ZIP data should not be empty, got \(zipData.count) bytes")

        // 4. Save ZIP to disk and extract it
        let zipPath = exportDirectory.appendingPathComponent("test_export.zip")
        try zipData.write(to: zipPath)

        // Extract ZIP to verify contents
        let extractPath = exportDirectory.appendingPathComponent("extracted")
        try FileManager.default.createDirectory(at: extractPath, withIntermediateDirectories: true)

        // Use real unzip command to extract
        let success = try extractZipUsingSystemCommand(from: zipPath, to: extractPath)
        #expect(success, "ZIP extraction should succeed")

        // 5. Verify extracted contents

        // Check notes.json exists
        let notesJsonPath = extractPath.appendingPathComponent("notes.json")
        #expect(FileManager.default.fileExists(atPath: notesJsonPath.path),
                "notes.json should exist in extracted ZIP")

        // Parse notes.json and verify structure
        let jsonData = try Data(contentsOf: notesJsonPath)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let enhancedData = try decoder.decode(EnhancedExportData.self, from: jsonData)

        #expect(enhancedData.notes.count == 2, "Should have 2 notes in JSON")
        #expect(enhancedData.audioMetadata?.count == 3, "Should have 3 audio metadata entries")

        // CRITICAL: Verify all audio files exist in the extracted ZIP
        let audioPath = extractPath.appendingPathComponent("audio")
        #expect(FileManager.default.fileExists(atPath: audioPath.path),
                "audio directory should exist in extracted ZIP")

        for audioFile in audioFiles {
            let extractedAudioPath = audioPath.appendingPathComponent(audioFile.name)
            #expect(FileManager.default.fileExists(atPath: extractedAudioPath.path),
                    "Audio file \(audioFile.name) should exist in extracted ZIP at: \(extractedAudioPath.path)")

            // Verify file size matches
            if let attributes = try? FileManager.default.attributesOfItem(atPath: extractedAudioPath.path),
               let fileSize = attributes[.size] as? Int64
            {
                #expect(fileSize == Int64(audioFile.size),
                        "Audio file size should match: expected \(audioFile.size), got \(fileSize)")
            }

            // Verify file content matches original
            let originalData = try Data(contentsOf: audioDirectory.appendingPathComponent(audioFile.name))
            let extractedData = try Data(contentsOf: extractedAudioPath)
            #expect(originalData == extractedData,
                    "Audio file content should match original for \(audioFile.name)")
        }

        // 6. Test round-trip: Import the ZIP back
        let (result, importedNotes) = try await importer.importNotes(
            from: zipData,
            format: .zip,
            options: ImportOptions(preserveIds: true)
        )

        #expect(result.imported == 2, "Should import 2 notes")
        #expect(importedNotes.count == 2, "Should return 2 notes")

        // Verify imported notes have audio references
        let sortedImported = importedNotes.sorted { $0.date > $1.date }
        #expect(sortedImported[0].audioRecordingIds?.count == 1, "First note should have 1 audio")
        #expect(sortedImported[1].audioRecordingIds?.count == 2, "Second note should have 2 audios")

        // Log success
        NSLog("✅ CRITICAL TEST PASSED: Audio files are properly included in ZIP exports")
    }

    @Test("Export handles large number of audio files efficiently")
    func largeScaleAudioExport() async throws {
        // Create a note with many audio recordings
        let audioIds = (0 ..< 20).map { _ in UUID() }

        let note = DayNote(
            id: UUID(),
            date: Date(),
            text: "Note with many audio recordings for stress testing",
            audioRecordingIds: audioIds,
            transcriptionStatus: .completed
        )

        // Create audio files
        let audioMetadataService = exporter.audioMetadataService as! RealWorldAudioMetadataService

        for (index, audioId) in audioIds.enumerated() {
            let fileName = "audio_\(audioId.uuidString).m4a"
            let audioData = createRealisticM4AAudioData(size: 10000 + (index * 1000))
            let audioURL = audioDirectory.appendingPathComponent(fileName)
            try audioData.write(to: audioURL)

            let recording = AudioRecording(
                id: audioId,
                noteId: note.id,
                fileName: fileName,
                duration: Double(10 + index),
                fileSize: Int64(10000 + (index * 1000)),
                createdAt: Date()
            )
            audioMetadataService.saveRecording(recording)
        }

        // Export and measure time
        let startTime = Date()
        let zipData = try exporter.export(notes: [note], format: .zip, includeStatistics: false)
        let exportTime = Date().timeIntervalSince(startTime)

        NSLog("Exported %d audio files in %.3f seconds", audioIds.count, exportTime)

        // Verify ZIP is reasonable size (20 files with metadata should be > 5KB)
        #expect(zipData.count > 5000, "ZIP should contain all audio files")
        #expect(exportTime < 10.0, "Export should complete within 10 seconds")

        // Extract and verify all files are present
        let zipPath = exportDirectory.appendingPathComponent("large_export.zip")
        try zipData.write(to: zipPath)

        let extractPath = exportDirectory.appendingPathComponent("large_extracted")
        try FileManager.default.createDirectory(at: extractPath, withIntermediateDirectories: true)

        _ = try extractZipUsingSystemCommand(from: zipPath, to: extractPath)

        // Count extracted audio files
        let audioPath = extractPath.appendingPathComponent("audio")
        let extractedFiles = try FileManager.default.contentsOfDirectory(atPath: audioPath.path)
        #expect(extractedFiles.count == audioIds.count,
                "Should have extracted all \(audioIds.count) audio files, got \(extractedFiles.count)")
    }

    @Test("Export handles missing audio files gracefully without crashing")
    func missingAudioFilesDoNotCrashExport() async throws {
        // Create note with references to non-existent audio files
        let existingAudioId = UUID()
        let missingAudioId1 = UUID()
        let missingAudioId2 = UUID()

        let note = DayNote(
            id: UUID(),
            date: Date(),
            text: "Note with some missing audio files",
            audioRecordingIds: [existingAudioId, missingAudioId1, missingAudioId2],
            transcriptionStatus: .failed
        )

        // Create only one actual audio file
        let audioMetadataService = exporter.audioMetadataService as! RealWorldAudioMetadataService

        // Create the existing audio file
        let existingFileName = "audio_\(existingAudioId.uuidString).m4a"
        let audioData = createRealisticM4AAudioData(size: 25000)
        try audioData.write(to: audioDirectory.appendingPathComponent(existingFileName))

        // Add metadata for all three (but only one file exists)
        for (index, audioId) in [existingAudioId, missingAudioId1, missingAudioId2].enumerated() {
            let recording = AudioRecording(
                id: audioId,
                noteId: note.id,
                fileName: "audio_\(audioId.uuidString).m4a",
                duration: 15.0,
                fileSize: 25000,
                createdAt: Date()
            )
            audioMetadataService.saveRecording(recording)
        }

        // Export should not crash despite missing files
        let zipData = try exporter.export(notes: [note], format: .zip, includeStatistics: false)

        #expect(zipData.count > 0, "Export should succeed even with missing files")

        // Extract and verify only existing file is included
        let zipPath = exportDirectory.appendingPathComponent("partial_export.zip")
        try zipData.write(to: zipPath)

        let extractPath = exportDirectory.appendingPathComponent("partial_extracted")
        try FileManager.default.createDirectory(at: extractPath, withIntermediateDirectories: true)

        _ = try extractZipUsingSystemCommand(from: zipPath, to: extractPath)

        // Check that only the existing audio file is in the ZIP
        let audioPath = extractPath.appendingPathComponent("audio")
        if FileManager.default.fileExists(atPath: audioPath.path) {
            let extractedFiles = try FileManager.default.contentsOfDirectory(atPath: audioPath.path)
            #expect(extractedFiles.count == 1, "Should only have 1 audio file (the existing one)")
            #expect(extractedFiles.first == existingFileName, "Should have the existing audio file")
        }
    }

    // MARK: - Helper Methods

    private func createRealisticM4AAudioData(size: Int) -> Data {
        var data = Data()

        // M4A file structure (simplified but more realistic)
        // File type box (ftyp)
        data.append(contentsOf: [0x00, 0x00, 0x00, 0x20]) // Size (32 bytes)
        data.append(contentsOf: [0x66, 0x74, 0x79, 0x70]) // "ftyp"
        data.append(contentsOf: [0x4D, 0x34, 0x41, 0x20]) // "M4A "
        data.append(contentsOf: [0x00, 0x00, 0x02, 0x00]) // Minor version
        data.append(contentsOf: [0x4D, 0x34, 0x41, 0x20]) // Compatible brand
        data.append(contentsOf: [0x69, 0x73, 0x6F, 0x6D]) // "isom"
        data.append(contentsOf: [0x69, 0x73, 0x6F, 0x32]) // "iso2"
        data.append(contentsOf: [0x6D, 0x70, 0x34, 0x31]) // "mp41"

        // Media data box (mdat) - simplified
        data.append(contentsOf: [0x00, 0x00, 0x00, 0x08]) // Size
        data.append(contentsOf: [0x6D, 0x64, 0x61, 0x74]) // "mdat"

        // Fill with pattern data to reach desired size
        let pattern = Data([0xAA, 0xBB, 0xCC, 0xDD])
        while data.count < size {
            data.append(pattern)
        }

        // Trim to exact size
        if data.count > size {
            data = data.prefix(size)
        }

        return data
    }

    private func extractZipUsingSystemCommand(from zipPath: URL, to extractPath: URL) throws -> Bool {
        #if os(macOS)
            // Use system unzip command for real extraction
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            task.arguments = ["-q", "-o", zipPath.path, "-d", extractPath.path]

            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = pipe

            try task.run()
            task.waitUntilExit()

            if task.terminationStatus != 0 {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let error = String(data: data, encoding: .utf8) ?? "Unknown error"
                NSLog("Unzip failed: %@", error)
                return false
            }

            return true
        #else
            // On iOS, use the ZipArchiver implementation
            if let zipArchiver = RealWorldZipArchiver() as? IZipArchiver {
                try zipArchiver.extractZipArchive(from: zipPath, to: extractPath)
                return true
            }
            return false
        #endif
    }
}

// MARK: - Real-World Test Support Classes

/// Real audio metadata service that uses actual file system
private class RealWorldAudioMetadataService: IAudioMetadataService {
    private var recordings: [UUID: AudioRecording] = [:]
    private let audioDir: URL

    var audioRecordingsDirectory: URL? { audioDir }

    init(audioDirectory: URL) {
        audioDir = audioDirectory
    }

    func loadRecordings(ids: [UUID]) -> [AudioRecording] {
        // Return recordings with correct file paths
        let loadedRecordings = ids.compactMap { recordings[$0] }
        // Update the recordings to ensure they point to our test directory
        return loadedRecordings.map { recording in
            var updatedRecording = recording
            // Ensure the file path uses our test directory
            return updatedRecording
        }
    }

    func loadRecording(id: UUID) -> AudioRecording? {
        recordings[id]
    }

    func saveRecording(_ recording: AudioRecording) {
        recordings[recording.id] = recording
    }

    func deleteRecording(_ id: UUID) -> Bool {
        recordings.removeValue(forKey: id) != nil
    }

    func loadAllRecordings() -> [AudioRecording] {
        Array(recordings.values)
    }
}

/// Real media manager for testing
private class RealWorldMediaManager: IMediaManager {
    private let mediaDir: URL
    var mediaAttachments: [UUID: MediaAttachment] = [:]

    init(mediaDirectory: URL) {
        mediaDir = mediaDirectory
        try? FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
    }

    func getAttachments(for _: UUID) -> [MediaAttachment] {
        []
    }

    func getMediaURL(for attachment: MediaAttachment, version _: MediaVersion) -> URL? {
        getMediaFilePath(for: attachment.id)
    }

    func getMediaFilePath(for id: UUID) -> URL? {
        mediaDir.appendingPathComponent("media_\(id.uuidString).jpg")
    }

    func saveMediaAttachments() {
        // No-op for testing
    }

    func addMediaAttachment(_ attachment: MediaAttachment) {
        mediaAttachments[attachment.id] = attachment
    }
}

/// Real ZIP archiver that uses system commands
private class RealWorldZipArchiver: IZipArchiver {
    func createZipArchive(from sourceDirectory: URL, to destinationURL: URL) throws {
        #if os(macOS)
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            task.arguments = ["-r", "-q", destinationURL.path, "."]
            task.currentDirectoryURL = sourceDirectory

            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = pipe

            try task.run()
            task.waitUntilExit()

            if task.terminationStatus != 0 {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let error = String(data: data, encoding: .utf8) ?? "Unknown error"
                throw NSError(domain: "ZipArchiver", code: 1, userInfo: [NSLocalizedDescriptionKey: error])
            }
        #else
            // On iOS, would need to use a library like ZIPFoundation
            throw NSError(domain: "ZipArchiver", code: 2, userInfo: [NSLocalizedDescriptionKey: "Not implemented on iOS"])
        #endif
    }

    func extractZipArchive(from sourceURL: URL, to destinationDirectory: URL) throws {
        #if os(macOS)
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            task.arguments = ["-q", "-o", sourceURL.path, "-d", destinationDirectory.path]

            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = pipe

            try task.run()
            task.waitUntilExit()

            if task.terminationStatus != 0 {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let error = String(data: data, encoding: .utf8) ?? "Unknown error"
                throw NSError(domain: "ZipArchiver", code: 1, userInfo: [NSLocalizedDescriptionKey: error])
            }
        #else
            // On iOS, would need to use a library like ZIPFoundation
            throw NSError(domain: "ZipArchiver", code: 2, userInfo: [NSLocalizedDescriptionKey: "Not implemented on iOS"])
        #endif
    }
}
