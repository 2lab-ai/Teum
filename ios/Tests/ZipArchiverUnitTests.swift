import Foundation
@testable import TeumApple
@testable import Mono
import Testing

/// Unit tests for ZipArchiver security features
struct ZipArchiverUnitTests {
    // MARK: - Path Validation Tests

    @Test("Validates safe paths correctly")
    func safePathValidation() async throws {
        let archiver = ZipArchiver()

        // These paths should be valid
        let validPaths = [
            "file.txt",
            "folder/file.txt",
            "folder/subfolder/file.txt",
            "file-with-dash.txt",
            "file_with_underscore.txt",
            "file.with.dots.txt",
        ]

        // Test that valid paths don't throw
        for path in validPaths {
            // Since validatePathSafety is private, we test it indirectly
            // by creating a safe archive with these paths
            let tempDir = FileManager.default.temporaryDirectory
            let sourceDir = tempDir.appendingPathComponent("source_\(UUID())")
            let testArchive = tempDir.appendingPathComponent("test.zip")

            try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
            let fileURL = sourceDir.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "test".write(to: fileURL, atomically: true, encoding: .utf8)

            // Should not throw for safe paths
            try archiver.createZipArchive(from: sourceDir, to: testArchive)

            // Clean up
            try? FileManager.default.removeItem(at: sourceDir)
            try? FileManager.default.removeItem(at: testArchive)
        }
    }

    @Test("Rejects malicious paths")
    func maliciousPathRejection() async throws {
        let archiver = ZipArchiver()
        let tempDir = FileManager.default.temporaryDirectory

        // Test various malicious path patterns
        let maliciousPaths = [
            "../etc/passwd",
            "../../etc/passwd",
            "../../../etc/passwd",
            "folder/../../../etc/passwd",
            "./../system/file",
            "..\\windows\\system32",
            "/etc/passwd",
            "C:\\Windows\\System32\\config",
            "file\0name.txt",
        ]

        for maliciousPath in maliciousPaths {
            let testArchive = tempDir.appendingPathComponent("malicious_\(UUID()).zip")
            let extractDir = tempDir.appendingPathComponent("extract_\(UUID())")

            // Create a malicious ZIP manually
            var zipData = Data()

            // Add minimal ZIP structure with malicious filename
            zipData.append(littleEndian: UInt32(0x0403_4B50)) // Local file header signature
            zipData.append(littleEndian: UInt16(0x0014)) // Version needed
            zipData.append(littleEndian: UInt16(0x0800)) // General purpose flags (UTF-8)
            zipData.append(littleEndian: UInt16(0)) // No compression
            zipData.append(littleEndian: UInt16(0)) // Mod time
            zipData.append(littleEndian: UInt16(0)) // Mod date
            zipData.append(littleEndian: UInt32(0)) // CRC-32
            zipData.append(littleEndian: UInt32(4)) // Compressed size
            zipData.append(littleEndian: UInt32(4)) // Uncompressed size

            let nameData = maliciousPath.data(using: .utf8) ?? Data()
            zipData.append(littleEndian: UInt16(nameData.count)) // File name length
            zipData.append(littleEndian: UInt16(0)) // Extra field length
            zipData.append(nameData) // File name
            zipData.append(Data("test".utf8)) // File content

            try zipData.write(to: testArchive)

            // Extraction should fail with security error
            #expect(throws: ZipError.self) {
                try archiver.extractZipArchive(from: testArchive, to: extractDir)
            }

            // Clean up
            try? FileManager.default.removeItem(at: testArchive)
            try? FileManager.default.removeItem(at: extractDir)
        }
    }

    @Test("Handles empty archives")
    func emptyArchive() async throws {
        let archiver = ZipArchiver()
        let tempDir = FileManager.default.temporaryDirectory
        let sourceDir = tempDir.appendingPathComponent("empty_\(UUID())")
        let testArchive = tempDir.appendingPathComponent("empty.zip")

        // Create empty directory
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)

        // Create archive from empty directory
        try archiver.createZipArchive(from: sourceDir, to: testArchive)

        // Archive should exist
        #expect(FileManager.default.fileExists(atPath: testArchive.path))

        // Should be able to extract empty archive
        let extractDir = tempDir.appendingPathComponent("extract_\(UUID())")
        try archiver.extractZipArchive(from: testArchive, to: extractDir)

        // Extract directory should exist
        #expect(FileManager.default.fileExists(atPath: extractDir.path))

        // Clean up
        try? FileManager.default.removeItem(at: sourceDir)
        try? FileManager.default.removeItem(at: testArchive)
        try? FileManager.default.removeItem(at: extractDir)
    }

    @Test("Creates and extracts basic archive")
    func basicArchiveOperations() async throws {
        let archiver = ZipArchiver()
        let tempDir = FileManager.default.temporaryDirectory
        let sourceDir = tempDir.appendingPathComponent("source_\(UUID())")
        let extractDir = tempDir.appendingPathComponent("extract_\(UUID())")
        let testArchive = tempDir.appendingPathComponent("test.zip")

        // Create test files
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)

        let testFiles = [
            "file1.txt": "Content of file 1",
            "file2.txt": "Content of file 2",
            "subfolder/file3.txt": "Content of file 3",
        ]

        for (path, content) in testFiles {
            let fileURL = sourceDir.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
        }

        // Create archive
        try archiver.createZipArchive(from: sourceDir, to: testArchive)
        #expect(FileManager.default.fileExists(atPath: testArchive.path))

        // Extract archive
        try archiver.extractZipArchive(from: testArchive, to: extractDir)

        // Verify extracted files
        for (path, expectedContent) in testFiles {
            let extractedFile = extractDir.appendingPathComponent(path)
            #expect(FileManager.default.fileExists(atPath: extractedFile.path))

            let content = try String(contentsOf: extractedFile)
            #expect(content == expectedContent)
        }

        // Clean up
        try? FileManager.default.removeItem(at: sourceDir)
        try? FileManager.default.removeItem(at: testArchive)
        try? FileManager.default.removeItem(at: extractDir)
    }
}

// MARK: - Helper Extensions

extension Data {
    mutating func append(littleEndian value: some FixedWidthInteger) {
        Swift.withUnsafeBytes(of: value.littleEndian) { bytes in
            append(contentsOf: bytes)
        }
    }
}
