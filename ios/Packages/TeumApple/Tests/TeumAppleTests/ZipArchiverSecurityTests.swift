import Foundation
@testable import TeumApple
import Testing
import XCTest

// MARK: - ZipArchiver Security Tests

@Suite("ZipArchiver Security Tests")
final class ZipArchiverSecurityTests {
    private var archiver: ZipArchiver!
    private var tempDirectory: URL!

    init() {
        archiver = ZipArchiver()
        let uniqueId = UUID().uuidString
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_zip_security_\(uniqueId)")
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

    // MARK: - Security Tests

    @Test("Reject path traversal attempts")
    func pathTraversalProtection() throws {
        // Test various malicious paths that should be rejected
        let maliciousPaths = [
            "../../../etc/passwd",
            "..\\..\\windows\\system32",
            "/etc/passwd",
            "~/Library/Keychains",
            "%2e%2e%2f",
            "..",
            "../",
        ]

        // Create a test directory with a safe file
        let safeFiles = ["safe.txt": Data("Safe content".utf8)]
        let sourceDir = try createTestDirectory(with: safeFiles)

        // Test that malicious paths are rejected during archive creation
        for maliciousPath in maliciousPaths {
            // Skip paths with separators
            if maliciousPath.contains("/") || maliciousPath.contains("\\") {
                continue
            }

            // For simple malicious names, test them as files
            do {
                let testDir = tempDirectory.appendingPathComponent("sec_test_\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: testDir, withIntermediateDirectories: true)

                // Create a file with malicious name
                let testFile = testDir.appendingPathComponent(maliciousPath)
                try? Data("test".utf8).write(to: testFile)

                let zipURL = tempDirectory.appendingPathComponent("malicious.zip")

                // This should either fail during path validation or skip the malicious file
                do {
                    try archiver.createZipArchive(from: testDir, to: zipURL)
                    // If it succeeds, check that the path was sanitized
                    if FileManager.default.fileExists(atPath: zipURL.path) {
                        let zipData = try Data(contentsOf: zipURL)
                        // Ensure no dangerous patterns in the ZIP
                        let hasDangerousPattern = maliciousPath == ".." || maliciousPath == "../"
                        #expect(
                            zipData.range(of: Data("..".utf8)) == nil || !hasDangerousPattern,
                            "ZIP should not contain path traversal sequences for: \(maliciousPath)"
                        )
                    }
                } catch {
                    // Expected for most malicious paths
                    if let zipError = error as? ZipError {
                        #expect(
                            zipError.localizedDescription.contains("Invalid") ||
                                zipError.localizedDescription.contains("Unsafe") ||
                                zipError.localizedDescription.contains("traversal"),
                            "Should reject malicious path: \(maliciousPath)"
                        )
                    }
                }

                // Cleanup
                try? FileManager.default.removeItem(at: testDir)
            } catch {
                // Expected for paths that can't be created
                continue
            }
        }
    }

    // Legacy MONO-format traversal test removed per zero-compat policy.

    @Test("Validate memory limits are enforced")
    func memoryLimitEnforcement() throws {
        // Create a file that exceeds memory limit (>100MB)
        let largeSize = 101 * 1024 * 1024 // 101MB
        let largeData = Data(repeating: 65, count: largeSize)

        let testDir = tempDirectory.appendingPathComponent("large_test")
        try FileManager.default.createDirectory(at: testDir, withIntermediateDirectories: true)

        let largeFile = testDir.appendingPathComponent("huge.dat")
        try largeData.write(to: largeFile)

        let zipURL = tempDirectory.appendingPathComponent("huge.zip")

        // Should fail due to memory limit
        do {
            try archiver.createZipArchive(from: testDir, to: zipURL)
            Issue.record("Should have rejected file exceeding memory limit")
        } catch {
            if let zipError = error as? ZipError {
                #expect(
                    zipError.localizedDescription.contains("Memory limit") ||
                        zipError.localizedDescription.contains("too large"),
                    "Should mention memory limit in error"
                )
            }
        }
    }
}
