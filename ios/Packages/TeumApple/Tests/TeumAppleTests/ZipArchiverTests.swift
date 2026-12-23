import Foundation
import TeumCore
@testable import TeumApple
import Testing
import XCTest

// MARK: - ZipArchiver Tests

@Suite("ZipArchiver Tests")
final class ZipArchiverTests {
    private var archiver: ZipArchiver!
    private var tempDirectory: URL!

    init() {
        archiver = ZipArchiver()
        let uniqueId = UUID().uuidString
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_zip_\(uniqueId)")
        try? FileManager.default.createDirectory(
            at: tempDirectory,
            withIntermediateDirectories: true
        )
    }

    deinit {
        // Cleanup
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    // MARK: - Helper Methods

    private func createTestDirectory(with files: [String: Data]) throws -> URL {
        let testDir = tempDirectory.appendingPathComponent("test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: testDir, withIntermediateDirectories: true)

        for (filename, data) in files {
            let fileURL = testDir.appendingPathComponent(filename)

            // Create subdirectories if needed
            if filename.contains("/") {
                let directory = fileURL.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }

            try data.write(to: fileURL)
        }

        return testDir
    }

    @Test("Only local, unlinked archives in temporary subdirectories use direct IO")
    func privateArchivePaths() throws {
        let archive = tempDirectory.appendingPathComponent("note.zip")
        #expect(ZipArchiver.isStagedArchive(archive))
        let shared = FileManager.default.temporaryDirectory.deletingLastPathComponent()
        #expect(!ZipArchiver.isStagedArchive(shared.appendingPathComponent("note.zip")))
        let link = tempDirectory.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: shared)
        #expect(!ZipArchiver.isStagedArchive(link.appendingPathComponent("note.zip")))
        let fileLink = tempDirectory.appendingPathComponent("link.zip")
        try FileManager.default.createSymbolicLink(at: fileLink, withDestinationURL: archive)
        #expect(!ZipArchiver.isStagedArchive(fileLink))
    }

    @Test("The real ZIP exporter and importer preserve a Korean note and its timestamp")
    @MainActor
    func noteRoundTrip() async throws {
        let note = DayNote(date: Date(timeIntervalSince1970: 1_700_000_000), text: "오늘의 메모 🎧")
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let exporter = NoteExporter(
            zipArchiver: archiver, audioMetadataService: AudioMetadataService(userDefaults: defaults)
        )
        let data = try exporter.export(notes: [note], format: .zip, includeStatistics: false)
        let importer = NoteImporter(zipArchiver: archiver)
        let result = try await importer.importNotes(from: data, format: .zip, options: ImportOptions(preserveIds: true))
        #expect(result.result.imported == 1)
        #expect(result.notes.map(\.id) == [note.id])
        #expect(result.notes.map(\.date) == [note.date])
        #expect(result.notes.map(\.text) == [note.text])
    }

    // MARK: - Basic Archive Tests

    @Test("Create ZIP from empty directory")
    func createZipFromEmptyDirectory() throws {
        let emptyDir = tempDirectory.appendingPathComponent("empty")
        try FileManager.default.createDirectory(at: emptyDir, withIntermediateDirectories: true)

        let zipURL = tempDirectory.appendingPathComponent("empty.zip")

        try archiver.createZipArchive(from: emptyDir, to: zipURL)

        // A ZIP without files is the 22-byte end record and nothing else.
        let zipData = try Data(contentsOf: zipURL)
        #expect(zipData == Data([0x50, 0x4B, 0x05, 0x06]) + Data(count: 18))

        let extracted = tempDirectory.appendingPathComponent("empty-extracted")
        try archiver.extractZipArchive(from: zipURL, to: extracted)
        #expect(try FileManager.default.contentsOfDirectory(atPath: extracted.path).isEmpty)
    }

    @Test("Create ZIP from directory with single file")
    func createZipWithSingleFile() throws {
        let files = ["test.txt": Data("Hello, World!".utf8)]
        let sourceDir = try createTestDirectory(with: files)

        let zipURL = tempDirectory.appendingPathComponent("single.zip")

        try archiver.createZipArchive(from: sourceDir, to: zipURL)

        #expect(FileManager.default.fileExists(atPath: zipURL.path), "ZIP file should be created")

        let zipData = try Data(contentsOf: zipURL)
        #expect(zipData.count > 13, "ZIP should be larger than original content")

        // Check if content is in ZIP (uncompressed)
        #expect(zipData.range(of: Data("Hello, World!".utf8)) != nil, "Should contain file content")
    }

    @Test("Create ZIP from directory with multiple files")
    func createZipWithMultipleFiles() throws {
        let files = [
            "file1.txt": Data("Content of file 1".utf8),
            "file2.txt": Data("Content of file 2".utf8),
            "file3.json": Data("{\"key\": \"value\"}".utf8),
        ]
        let sourceDir = try createTestDirectory(with: files)

        let zipURL = tempDirectory.appendingPathComponent("multiple.zip")

        try archiver.createZipArchive(from: sourceDir, to: zipURL)

        #expect(FileManager.default.fileExists(atPath: zipURL.path), "ZIP file should be created")

        let zipData = try Data(contentsOf: zipURL)

        // Check if all content is in ZIP
        #expect(zipData.range(of: Data("Content of file 1".utf8)) != nil, "Should contain file1 content")
        #expect(zipData.range(of: Data("Content of file 2".utf8)) != nil, "Should contain file2 content")
        #expect(zipData.range(of: Data("{\"key\": \"value\"}".utf8)) != nil, "Should contain JSON content")
    }

    @Test("Create ZIP with subdirectories")
    func createZipWithSubdirectories() throws {
        let files = [
            "root.txt": Data("Root file".utf8),
            "subdir/file1.txt": Data("Subdir file 1".utf8),
            "subdir/nested/file2.txt": Data("Nested file 2".utf8),
            "another/file3.txt": Data("Another file 3".utf8),
        ]
        let sourceDir = try createTestDirectory(with: files)

        let zipURL = tempDirectory.appendingPathComponent("nested.zip")

        try archiver.createZipArchive(from: sourceDir, to: zipURL)

        #expect(FileManager.default.fileExists(atPath: zipURL.path), "ZIP file should be created")

        let zipData = try Data(contentsOf: zipURL)

        // Check if all content and paths are preserved
        #expect(zipData.range(of: Data("Root file".utf8)) != nil, "Should contain root file")
        #expect(zipData.range(of: Data("subdir/file1.txt".utf8)) != nil, "Should contain subdir path")
        #expect(zipData.range(of: Data("Nested file 2".utf8)) != nil, "Should contain nested file")
    }

    // MARK: - Extract Tests

    @Test("Extract ZIP with JSON content")
    func extractZipWithJson() throws {
        // Create a ZIP with JSON
        let jsonContent = """
        {
            "version": "2.0",
            "exportDate": "2025-01-01T00:00:00Z",
            "notes": []
        }
        """

        let files = ["notes.json": Data(jsonContent.utf8)]
        let sourceDir = try createTestDirectory(with: files)

        let zipURL = tempDirectory.appendingPathComponent("json.zip")
        try archiver.createZipArchive(from: sourceDir, to: zipURL)

        // Extract
        let extractDir = tempDirectory.appendingPathComponent("extract")
        try archiver.extractZipArchive(from: zipURL, to: extractDir)

        // Verify extraction
        let extractedJsonURL = extractDir.appendingPathComponent("notes.json")
        #expect(FileManager.default.fileExists(atPath: extractedJsonURL.path), "JSON file should be extracted")

        let extractedData = try Data(contentsOf: extractedJsonURL)
        let extractedString = String(data: extractedData, encoding: .utf8)
        #expect(extractedString?.contains("\"version\": \"2.0\"") == true, "Should extract correct JSON content")
    }

    @Test("Extract ZIP with audio and media directories")
    func extractZipWithMediaDirectories() throws {
        // Create ZIP with structured directories
        let jsonContent = """
        {"version": "2.0", "notes": []}
        """

        let files = [
            "notes.json": Data(jsonContent.utf8),
            "audio/audio_123.m4a": Data("Audio data".utf8),
            "media/media_456.jpg": Data("Image data".utf8),
        ]
        let sourceDir = try createTestDirectory(with: files)

        let zipURL = tempDirectory.appendingPathComponent("media.zip")
        try archiver.createZipArchive(from: sourceDir, to: zipURL)

        // Extract
        let extractDir = tempDirectory.appendingPathComponent("extract")
        try archiver.extractZipArchive(from: zipURL, to: extractDir)

        // Verify structure
        let notesPath = extractDir.appendingPathComponent("notes.json").path
        #expect(FileManager.default.fileExists(atPath: notesPath), "notes.json should exist")
        let audioPath = extractDir.appendingPathComponent("audio").path
        #expect(FileManager.default.fileExists(atPath: audioPath), "audio directory should exist")
        let mediaPath = extractDir.appendingPathComponent("media").path
        #expect(FileManager.default.fileExists(atPath: mediaPath), "media directory should exist")
    }

    // MARK: - Round-trip Tests

    @Test("Round-trip: Create and extract ZIP")
    func roundTripCreateAndExtract() throws {
        // Create original files
        let originalFiles = [
            "file1.txt": Data("Content 1".utf8),
            "dir/file2.txt": Data("Content 2".utf8),
            "notes.json": Data("{\"test\": true}".utf8),
        ]
        let sourceDir = try createTestDirectory(with: originalFiles)

        // Create ZIP
        let zipURL = tempDirectory.appendingPathComponent("roundtrip.zip")
        try archiver.createZipArchive(from: sourceDir, to: zipURL)

        // Extract ZIP
        let extractDir = tempDirectory.appendingPathComponent("extracted")
        try archiver.extractZipArchive(from: zipURL, to: extractDir)

        // Verify extracted content
        for (filename, originalData) in originalFiles where filename == "notes.json" {
            // JSON should be extracted
            let extractedURL = extractDir.appendingPathComponent(filename)
            #expect(FileManager.default.fileExists(atPath: extractedURL.path), "\(filename) should be extracted")

            if FileManager.default.fileExists(atPath: extractedURL.path) {
                let extractedData = try Data(contentsOf: extractedURL)
                #expect(extractedData == originalData, "\(filename) content should match")
            }
        }
    }

    // MARK: - Large File Tests

    @Test("Handle large files in ZIP")
    func largeFilesInZip() throws {
        // Create a large file (1MB)
        let largeData = Data(repeating: 65, count: 1024 * 1024) // 1MB of 'A's
        let files = [
            "large.dat": largeData,
            "small.txt": Data("Small file".utf8),
        ]
        let sourceDir = try createTestDirectory(with: files)

        let zipURL = tempDirectory.appendingPathComponent("large.zip")

        try archiver.createZipArchive(from: sourceDir, to: zipURL)

        #expect(FileManager.default.fileExists(atPath: zipURL.path), "ZIP should be created")

        let zipData = try Data(contentsOf: zipURL)
        #expect(zipData.count > 1024 * 1024, "ZIP should contain the large file")
    }

    // MARK: - Binary File Tests

    @Test("Handle binary files in ZIP")
    func binaryFilesInZip() throws {
        // Create mock binary files
        let m4aHeader = Data([0x00, 0x00, 0x00, 0x20, 0x66, 0x74, 0x79, 0x70, 0x4D, 0x34, 0x41]) // M4A header
        let jpegHeader = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46]) // JPEG header
        let pngHeader = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) // PNG header

        let files = [
            "audio/test.m4a": m4aHeader + Data("Audio content".utf8),
            "media/test.jpg": jpegHeader + Data("JPEG content".utf8),
            "media/test.png": pngHeader + Data("PNG content".utf8),
        ]
        let sourceDir = try createTestDirectory(with: files)

        let zipURL = tempDirectory.appendingPathComponent("binary.zip")

        try archiver.createZipArchive(from: sourceDir, to: zipURL)

        #expect(FileManager.default.fileExists(atPath: zipURL.path), "ZIP should be created")

        let zipData = try Data(contentsOf: zipURL)

        // Check for file signatures in ZIP
        #expect(zipData.range(of: m4aHeader) != nil, "Should contain M4A header")
        #expect(zipData.range(of: jpegHeader) != nil, "Should contain JPEG header")
        #expect(zipData.range(of: pngHeader) != nil, "Should contain PNG header")
    }

    // MARK: - Error Handling Tests

    @Test("Handle non-existent source directory")
    func nonExistentSourceDirectory() throws {
        let nonExistentDir = tempDirectory.appendingPathComponent("does_not_exist")
        let zipURL = tempDirectory.appendingPathComponent("output.zip")

        do {
            try archiver.createZipArchive(from: nonExistentDir, to: zipURL)
            Issue.record("Should throw error for non-existent directory")
        } catch {
            // Expected error
            #expect(error is CocoaError, "Should throw file system error")
        }
    }

    @Test("Handle invalid ZIP file for extraction")
    func invalidZipExtraction() throws {
        // Create a non-ZIP file
        let invalidZipURL = tempDirectory.appendingPathComponent("invalid.zip")
        try Data("This is not a ZIP file".utf8).write(to: invalidZipURL)

        let extractDir = tempDirectory.appendingPathComponent("extract")

        // Zero-compat policy: non-ZIP inputs must be rejected with an error
        #expect(throws: ZipError.self) {
            try archiver.extractZipArchive(from: invalidZipURL, to: extractDir)
        }
    }

    // MARK: - Special Character Tests

    @Test("Handle files with special characters")
    func specialCharacterFilenames() throws {
        let files = [
            "file with spaces.txt": Data("Content with spaces".utf8),
            "file-with-dashes.txt": Data("Content with dashes".utf8),
            "file_with_underscores.txt": Data("Content with underscores".utf8),
            "文件.txt": Data("Chinese filename".utf8),
            "файл.txt": Data("Russian filename".utf8),
        ]
        let sourceDir = try createTestDirectory(with: files)

        let zipURL = tempDirectory.appendingPathComponent("special.zip")

        try archiver.createZipArchive(from: sourceDir, to: zipURL)

        #expect(FileManager.default.fileExists(atPath: zipURL.path), "ZIP should be created")

        let zipData = try Data(contentsOf: zipURL)

        // Check that content is preserved
        #expect(zipData.range(of: Data("Content with spaces".utf8)) != nil, "Should contain spaced filename content")
        #expect(zipData.range(of: Data("Chinese filename".utf8)) != nil, "Should contain Chinese filename content")
    }

    // MARK: - Performance Tests

    @Test("Performance: Create ZIP with many files")
    func performanceManyFiles() throws {
        var files: [String: Data] = [:]

        // Create 100 small files
        for index in 0 ..< 100 {
            files["file_\(index).txt"] = Data("Content of file \(index)".utf8)
        }

        let sourceDir = try createTestDirectory(with: files)
        let zipURL = tempDirectory.appendingPathComponent("many_files.zip")

        let startTime = Date()
        try archiver.createZipArchive(from: sourceDir, to: zipURL)
        let duration = Date().timeIntervalSince(startTime)

        #expect(FileManager.default.fileExists(atPath: zipURL.path), "ZIP should be created")
        #expect(duration < 5.0, "Should create ZIP with 100 files in less than 5 seconds")

        let zipData = try Data(contentsOf: zipURL)
        #expect(zipData.count > 1000, "ZIP should contain all files")
    }
}
