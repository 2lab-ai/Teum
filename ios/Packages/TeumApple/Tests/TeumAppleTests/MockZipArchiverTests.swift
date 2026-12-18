@testable import TeumCore
@testable import TeumApple
import Foundation
import XCTest

final class MockZipArchiverTests: XCTestCase {
    func testMockZipArchiverRoundTrip() throws {
        let mock = MockZipArchiver()
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("test_mock_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Create source directory with test files
        let sourceDir = tempDir.appendingPathComponent("source")
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)

        let notesJSON = sourceDir.appendingPathComponent("notes.json")
        let audioDir = sourceDir.appendingPathComponent("audio")
        try FileManager.default.createDirectory(at: audioDir, withIntermediateDirectories: true)

        let testData = Data("test notes data".utf8)
        let audioData = Data("test audio data".utf8)

        try testData.write(to: notesJSON)
        try audioData.write(to: audioDir.appendingPathComponent("test.m4a"))

        // Create ZIP
        let zipURL = tempDir.appendingPathComponent("test.zip")
        try mock.createZipArchive(from: sourceDir, to: zipURL)

        // Verify ZIP was created
        XCTAssertTrue(FileManager.default.fileExists(atPath: zipURL.path))

        // Debug: Check what was captured
        NSLog("Files captured during create: %@", mock.lastCreatedZipContent.keys.sorted().joined(separator: ", "))
        NSLog("Files in extractedFiles: %@", mock.extractedFiles.keys.sorted().joined(separator: ", "))

        // Extract ZIP to new location
        let extractDir = tempDir.appendingPathComponent("extract")
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
        try mock.extractZipArchive(from: zipURL, to: extractDir)

        // Debug: Check what was extracted
        if let contents = try? FileManager.default.contentsOfDirectory(
            at: extractDir,
            includingPropertiesForKeys: nil
        ) {
            NSLog("Extracted contents: %@", contents.map(\.lastPathComponent).joined(separator: ", "))
        }

        // Verify extracted files
        let extractedNotesJSON = extractDir.appendingPathComponent("notes.json")
        let extractedAudio = extractDir.appendingPathComponent("audio/test.m4a")

        XCTAssertTrue(FileManager.default.fileExists(atPath: extractedNotesJSON.path), "notes.json should be extracted")
        XCTAssertTrue(FileManager.default.fileExists(atPath: extractedAudio.path), "audio file should be extracted")

        // Verify content
        let extractedNotesData = try Data(contentsOf: extractedNotesJSON)
        XCTAssertEqual(extractedNotesData, testData, "Extracted notes.json should match original")

        let extractedAudioData = try Data(contentsOf: extractedAudio)
        XCTAssertEqual(extractedAudioData, audioData, "Extracted audio should match original")
    }
}
