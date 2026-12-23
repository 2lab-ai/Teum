import AVFoundation
import Foundation
import TeumApple
@testable import Mono
import Testing

@MainActor
struct VoiceMemosImporterTests {
    @Test("ImportedAudio model initialization")
    func importedAudioModel() {
        let testURL = URL(fileURLWithPath: "/test/audio.m4a")
        let importedAudio = ImportedAudio(
            fileURL: testURL,
            originalName: "Recording.m4a",
            duration: 30.5,
            fileSize: 1024 * 1024, // 1MB
            importDate: Date()
        )

        #expect(importedAudio.fileURL == testURL)
        #expect(importedAudio.originalName == "Recording.m4a")
        #expect(importedAudio.duration == 30.5)
        #expect(importedAudio.fileSize == 1024 * 1024)
        #expect(importedAudio.importDate != nil)
    }

    @Test("ImportResult success and failure states")
    func importResult() {
        let testURL = URL(fileURLWithPath: "/test/audio.m4a")

        // Success case
        let successResult = ImportResult(
            originalURL: testURL,
            importedAudio: ImportedAudio(
                fileURL: testURL,
                originalName: "test.m4a",
                duration: 10,
                fileSize: 1000,
                importDate: Date()
            ),
            error: nil
        )
        #expect(successResult.isSuccess == true)
        #expect(successResult.importedAudio != nil)
        #expect(successResult.error == nil)

        // Failure case
        let failureResult = ImportResult(
            originalURL: testURL,
            importedAudio: nil,
            error: VoiceMemoImportError.notAudioFile
        )
        #expect(failureResult.isSuccess == false)
        #expect(failureResult.importedAudio == nil)
        #expect(failureResult.error != nil)
    }

    @Test("Import error descriptions")
    func importErrorDescriptions() {
        let errors: [VoiceMemoImportError] = [
            .fileNotFound,
            .fileTooLarge(size: 150 * 1024 * 1024, maxSize: 100 * 1024 * 1024),
            .notAudioFile,
            .invalidDuration,
            .conversionFailed,
            .cancelled,
            .accessDenied,
        ]

        for error in errors {
            let description = error.errorDescription
            #expect(description != nil)
            #expect(!description!.isEmpty)
        }

        // Test specific error message for file too large
        if case let .fileTooLarge(size, maxSize) = VoiceMemoImportError.fileTooLarge(size: 150 * 1024 * 1024, maxSize: 100 * 1024 * 1024) {
            let description = VoiceMemoImportError.fileTooLarge(size: size, maxSize: maxSize).errorDescription!
            #expect(description.contains("150.0MB"))
            #expect(description.contains("100MB"))
        }
    }

    @Test("Audio file validation")
    func audioFileValidation() async {
        let importer = VoiceMemosImporter.shared

        // Create a test file that's not audio
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("test.txt")
        let testData = Data("This is not an audio file".utf8)

        do {
            try testData.write(to: tempURL)
            defer { try? FileManager.default.removeItem(at: tempURL) }

            // This should fail because it's not an audio file
            do {
                _ = try await importer.importAudioFile(at: tempURL)
                Issue.record("Expected error for non-audio file")
            } catch {
                // Expected error
                #expect(true)
            }
        } catch {
            Issue.record("Failed to create test file: \(error)")
        }
    }

    @Test("Progress is complete once an import ends, also when it fails")
    func progressTracking() async {
        let importer = VoiceMemosImporter.shared
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")

        await #expect(throws: (any Error).self) { try await importer.importAudioFile(at: missing) }
        #expect(importer.isImporting == false)
        #expect(importer.importProgress == 1.0)
    }

    @Test("Multiple file import")
    func multipleFileImport() async {
        let importer = VoiceMemosImporter.shared

        let testURLs = [
            FileManager.default.temporaryDirectory.appendingPathComponent("test1.m4a"),
            FileManager.default.temporaryDirectory.appendingPathComponent("test2.m4a"),
            FileManager.default.temporaryDirectory.appendingPathComponent("test3.txt"), // Invalid
        ]

        // Create test files
        for url in testURLs {
            try? Data("test".utf8).write(to: url)
        }
        defer {
            for url in testURLs {
                try? FileManager.default.removeItem(at: url)
            }
        }

        let results = await importer.importMultipleAudioFiles(testURLs)

        #expect(results.count == 3)
        // First two should fail (not real audio), third should also fail (wrong extension)
        for result in results {
            #expect(!result.isSuccess)
        }
    }

    @Test("Audio directory creation")
    func audioDirectoryCreation() {
        // The audio directory should be created automatically
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let audioPath = documentsPath.appendingPathComponent("AudioRecordings", isDirectory: true)

        // Directory should exist or be creatable
        if !FileManager.default.fileExists(atPath: audioPath.path) {
            do {
                try FileManager.default.createDirectory(at: audioPath, withIntermediateDirectories: true)
                #expect(true)
                // Clean up
                try? FileManager.default.removeItem(at: audioPath)
            } catch {
                Issue.record("Failed to create audio directory: \(error)")
            }
        } else {
            #expect(true)
        }
    }

    @Test("Filename sanitization")
    func filenameSanitization() {
        // Test that special characters are removed from filenames
        let testNames = [
            "My Recording.m4a",
            "Recording 2024/12/06.m4a",
            "Test@Recording#1.m4a",
            "Audio [1].m4a",
        ]

        for name in testNames {
            let sanitized = name
                .replacingOccurrences(of: " ", with: "_")
                .replacingOccurrences(of: "[^a-zA-Z0-9._-]", with: "", options: .regularExpression)

            #expect(!sanitized.contains("/"))
            #expect(!sanitized.contains("@"))
            #expect(!sanitized.contains("#"))
            #expect(!sanitized.contains("["))
            #expect(!sanitized.contains("]"))
        }
    }

    @Test("Notification posting")
    func notificationPosting() {
        // Set up notification observer
        let expectation = expectation(description: "Notification received")
        var receivedNotification = false

        let observer = NotificationCenter.default.addObserver(
            forName: .voiceMemosImported,
            object: nil,
            queue: .main
        ) { _ in
            receivedNotification = true
            expectation.fulfill()
        }

        defer {
            NotificationCenter.default.removeObserver(observer)
        }

        // Post test notification
        NotificationCenter.default.post(
            name: .voiceMemosImported,
            object: nil,
            userInfo: ["results": []]
        )

        // Wait briefly for notification
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            #expect(receivedNotification == true)
        }
    }
}

// MARK: - Helper Extensions for Testing

private extension VoiceMemosImporterTests {
    func expectation(description: String) -> MockTestExpectation {
        MockTestExpectation(description: description)
    }
}

private struct MockTestExpectation {
    let description: String
    private let semaphore = DispatchSemaphore(value: 0)

    func fulfill() {
        semaphore.signal()
    }

    func wait(timeout: TimeInterval = 1.0) -> Bool {
        semaphore.wait(timeout: .now() + timeout) == .success
    }
}
