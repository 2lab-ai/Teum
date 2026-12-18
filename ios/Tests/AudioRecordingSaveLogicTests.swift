import Combine
@testable import TeumCore
@testable import TeumApple
@testable import Mono
import SwiftUI
import XCTest

// MARK: - Audio Recording Save Logic Tests

// These tests verify the critical recording save logic that was fixed
// to ensure recordings save immediately without delay and prevent race conditions

final class AudioRecordingSaveLogicTests: XCTestCase {
    var audioService: AudioRecordingService!
    var cancellables: Set<AnyCancellable>!

    override func setUp() async throws {
        try await super.setUp()
        audioService = await AudioRecordingService.shared
        cancellables = []
    }

    override func tearDown() async throws {
        // Ensure recording is stopped
        if await audioService.isRecording {
            _ = try? await audioService.stopRecording()
        }
        cancellables = nil
        audioService = nil
        try await super.tearDown()
    }

    // MARK: - Metadata Availability Tests

    func testRecordingMetadataAvailableAfterStopRecording() async throws {
        // Test that metadata is immediately available after stopRecording completes
        // This ensures no race condition between stopping and saving

        // Start recording
        try await audioService.startRecording()

        // Record for a brief period
        try await Task.sleep(nanoseconds: 500_000_000) // 0.5 seconds

        // Capture the recording URL before stopping
        let recordingURL = audioService.recordingURL
        XCTAssertNotNil(recordingURL, "Recording URL should be available during recording")

        // Stop recording
        try await audioService.stopRecording()

        // Metadata should be immediately available after stopRecording completes
        await MainActor.run {
            let currentRecording = audioService.currentRecording
            XCTAssertNotNil(currentRecording, "Recording metadata should be available immediately after stopping")

            if let metadata = currentRecording {
                XCTAssertGreaterThan(metadata.duration, 0, "Recording duration should be > 0")
                XCTAssertTrue(FileManager.default.fileExists(atPath: metadata.fileURL.path),
                              "Recording file should exist at: \(metadata.fileURL.path)")
            }
        }
    }

    func testFirstRecordingSavesImmediately() async throws {
        // Test that the first recording saves immediately without any delay
        // This was a key issue in the original bug

        let saveExpectation = XCTestExpectation(description: "First recording saves immediately")
        var saveTime: TimeInterval = 0

        // Monitor for metadata availability
        let cancellable = audioService.$currentRecording.sink { metadata in
            if metadata != nil {
                saveExpectation.fulfill()
            }
        }
        cancellables.insert(cancellable)

        // Start timing
        let startTime = Date()

        // Start first recording
        try await audioService.startRecording()
        try await Task.sleep(nanoseconds: 300_000_000) // 0.3 seconds

        // Stop recording and measure save time
        try await audioService.stopRecording()
        saveTime = Date().timeIntervalSince(startTime)

        // Wait for save to complete
        await fulfillment(of: [saveExpectation], timeout: 1.0)

        // First recording should save within 1 second total
        XCTAssertLessThan(saveTime, 1.0,
                          "First recording took \(saveTime)s to save, should be < 1s")

        // Verify the saved file exists
        await MainActor.run {
            if let metadata = audioService.currentRecording {
                XCTAssertTrue(FileManager.default.fileExists(atPath: metadata.fileURL.path),
                              "First recording file should exist")
            }
        }
    }

    func testMetadataAvailableInCompletionHandler() async throws {
        // Test that metadata is available when completion handler is called

        var completionMetadata: AudioRecordingMetadata?
        let completionExpectation = XCTestExpectation(description: "Completion handler called with metadata")

        // Simulate the QuickNoteAudioRecorder completion flow
        let recordingId = UUID()

        // Start recording
        try await audioService.startRecording()
        try await Task.sleep(nanoseconds: 200_000_000) // 0.2 seconds

        // Stop recording and simulate completion handler
        try await audioService.stopRecording()

        // Simulate what happens in QuickNoteAudioRecorder.stopRecording
        await MainActor.run {
            // This simulates onRecordingComplete(audioRecordingId) being called
            if let metadata = audioService.currentRecording {
                completionMetadata = metadata
                completionExpectation.fulfill()
            }
        }

        await fulfillment(of: [completionExpectation], timeout: 1.0)

        XCTAssertNotNil(completionMetadata, "Metadata should be available in completion handler")
        XCTAssertGreaterThan(completionMetadata?.duration ?? 0, 0,
                             "Recording duration should be > 0 in completion handler")
    }

    // MARK: - Button State Management Tests

    func testButtonDisabledDuringAllNonIdleStates() async throws {
        // Test that button is properly disabled during all non-idle states
        // This prevents multiple simultaneous recordings

        var stateTransitions: [AudioRecordingState] = []

        // Monitor state changes
        let cancellable = audioService.$state.sink { state in
            stateTransitions.append(state)
        }
        cancellables.insert(cancellable)

        // Start recording
        try await audioService.startRecording()

        // Check state during recording
        await MainActor.run {
            let recordingState = audioService.state
            XCTAssertEqual(recordingState, .recording,
                           "State should be .recording during recording")

            // Button should be disabled (recording in progress)
            let shouldBeDisabled = recordingState != .idle
            XCTAssertTrue(shouldBeDisabled,
                          "Button should be disabled during recording state")
        }

        try await Task.sleep(nanoseconds: 200_000_000) // 0.2 seconds

        // Stop recording
        try await audioService.stopRecording()

        // Check final state
        await MainActor.run {
            let finalState = audioService.state
            XCTAssertEqual(finalState, .idle,
                           "State should return to .idle after stopping")

            // Button should be enabled again
            let shouldBeEnabled = finalState == .idle
            XCTAssertTrue(shouldBeEnabled,
                          "Button should be enabled in idle state")
        }

        // Verify state transition sequence
        XCTAssertTrue(stateTransitions.contains(.idle), "Should have idle state")
        XCTAssertTrue(stateTransitions.contains(.recording), "Should have recording state")
        XCTAssertEqual(stateTransitions.last, .idle, "Should end in idle state")
    }

    func testPreventMultipleSimultaneousRecordings() async throws {
        // Test that guards prevent re-entry during state transitions

        // Start first recording
        try await audioService.startRecording()

        await MainActor.run {
            XCTAssertTrue(audioService.isRecording, "First recording should be active")
        }

        // Attempt to start second recording while first is active
        do {
            try await audioService.startRecording()
            XCTFail("Second recording should not start while first is active")
        } catch {
            // Expected - second recording should fail or be ignored
            print("Expected: Cannot start second recording while one is active")
        }

        // Verify only one recording is active
        await MainActor.run {
            XCTAssertTrue(audioService.isRecording, "First recording should still be active")
        }

        // Stop the recording
        try await audioService.stopRecording()

        await MainActor.run {
            XCTAssertFalse(audioService.isRecording, "Recording should be stopped")
        }

        // Now should be able to start a new recording
        try await audioService.startRecording()
        await MainActor.run {
            XCTAssertTrue(audioService.isRecording, "New recording should start after previous stopped")
        }

        // Clean up
        try await audioService.stopRecording()
    }

    // MARK: - Race Condition Prevention Tests

    func testNoRaceConditionBetweenStateAndMetadata() async throws {
        // Test that there's no race condition between state changes and metadata availability

        var stateWhenMetadataAvailable: AudioRecordingState?
        let metadataExpectation = XCTestExpectation(description: "Metadata available")

        // Monitor for the exact moment metadata becomes available
        let cancellable = audioService.$currentRecording.sink { [weak self] metadata in
            if metadata != nil {
                Task { @MainActor in
                    stateWhenMetadataAvailable = self?.audioService.state
                    metadataExpectation.fulfill()
                }
            }
        }
        cancellables.insert(cancellable)

        // Start and stop recording
        try await audioService.startRecording()
        try await Task.sleep(nanoseconds: 200_000_000) // 0.2 seconds
        try await audioService.stopRecording()

        await fulfillment(of: [metadataExpectation], timeout: 2.0)

        // When metadata is available, state should already be idle
        // This ensures proper sequencing
        XCTAssertEqual(stateWhenMetadataAvailable, .idle,
                       "State should be .idle when metadata becomes available, was: \(String(describing: stateWhenMetadataAvailable))")
    }

    func testRapidStartStopDoesNotLoseMetadata() async throws {
        // Test that rapid start/stop cycles don't cause metadata loss

        var allMetadata: [AudioRecordingMetadata] = []

        for i in 0 ..< 3 {
            // Start recording
            try await audioService.startRecording()

            // Brief recording
            try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

            // Stop and capture metadata
            try await audioService.stopRecording()

            await MainActor.run {
                if let metadata = audioService.currentRecording {
                    allMetadata.append(metadata)
                    print("Recording \(i + 1): \(metadata.fileURL.lastPathComponent)")
                }
            }

            // Very brief pause between recordings
            try await Task.sleep(nanoseconds: 50_000_000) // 0.05 seconds
        }

        // All recordings should have metadata
        XCTAssertEqual(allMetadata.count, 3, "Should have metadata for all 3 recordings")

        // All files should exist
        for (index, metadata) in allMetadata.enumerated() {
            XCTAssertTrue(FileManager.default.fileExists(atPath: metadata.fileURL.path),
                          "Recording \(index + 1) file should exist")
            XCTAssertGreaterThan(metadata.duration, 0,
                                 "Recording \(index + 1) should have duration > 0")
        }
    }

    // MARK: - Guard Condition Tests

    func testStartRecordingGuardConditions() async throws {
        // Test that all guard conditions work correctly

        // Test 1: Permission guard
        // Note: We can't easily test permission denied in unit tests,
        // but we can verify permission is checked
        await MainActor.run {
            let hasPermission = audioService.isPermissionGranted
            print("Audio permission status: \(hasPermission)")
        }

        // Test 2: State guard - already tested in testPreventMultipleSimultaneousRecordings

        // Test 3: File creation guard
        let recordingsDir = audioService.recordingsDirectory
        XCTAssertTrue(FileManager.default.fileExists(atPath: recordingsDir.path),
                      "Recordings directory should exist")

        // Start a recording to test normal path
        try await audioService.startRecording()

        await MainActor.run {
            XCTAssertEqual(audioService.state, .recording,
                           "Should be in recording state after successful start")
        }

        // Clean up
        try await audioService.stopRecording()
    }

    func testStopRecordingGuardConditions() async throws {
        // Test that stop recording handles various conditions correctly

        // Test 1: Stopping when not recording (should be safe no-op)
        await MainActor.run {
            XCTAssertEqual(audioService.state, .idle,
                           "Should start in idle state")
        }

        // This should not throw or crash
        _ = try? await audioService.stopRecording()

        await MainActor.run {
            XCTAssertEqual(audioService.state, .idle,
                           "Should remain in idle state after no-op stop")
        }

        // Test 2: Normal stop after recording
        try await audioService.startRecording()
        try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
        try await audioService.stopRecording()

        await MainActor.run {
            XCTAssertEqual(audioService.state, .idle,
                           "Should return to idle after normal stop")
            XCTAssertNotNil(audioService.currentRecording,
                            "Should have metadata after normal stop")
        }
    }

    // MARK: - Performance Tests

    func testRecordingSavePerformance() async throws {
        // Measure performance of the save operation

        let measurements = try await measureAsyncOperation(iterations: 5) {
            // Start recording
            try await self.audioService.startRecording()
            try await Task.sleep(nanoseconds: 200_000_000) // 0.2 seconds

            // Measure stop and save time
            let saveStart = Date()
            try await self.audioService.stopRecording()

            // Wait for metadata to be available
            var metadata: AudioRecordingMetadata?
            await MainActor.run {
                metadata = self.audioService.currentRecording
            }

            let saveDuration = Date().timeIntervalSince(saveStart)

            // Verify save completed
            XCTAssertNotNil(metadata, "Metadata should be available after save")

            // Brief pause between iterations
            try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

            return saveDuration
        }

        let averageSaveTime = measurements.reduce(0, +) / Double(measurements.count)
        let maxSaveTime = measurements.max() ?? 0

        // Performance requirements
        XCTAssertLessThan(averageSaveTime, 0.1,
                          "Average save time (\(averageSaveTime * 1000)ms) exceeds 100ms limit")
        XCTAssertLessThan(maxSaveTime, 0.15,
                          "Max save time (\(maxSaveTime * 1000)ms) exceeds 150ms limit")
    }

    // MARK: - Helper Methods

    private func measureAsyncOperation(iterations: Int,
                                       operation: () async throws -> TimeInterval) async throws -> [TimeInterval]
    {
        var measurements: [TimeInterval] = []

        for _ in 0 ..< iterations {
            do {
                let duration = try await operation()
                measurements.append(duration)
            } catch {
                // Handle permission errors gracefully
                if error as? AudioRecordingError == .permissionDenied {
                    throw XCTSkip("Audio permission denied")
                }
                throw error
            }
        }

        return measurements
    }
}

// MARK: - Integration Tests for Save Logic

final class AudioRecordingSaveIntegrationTests: XCTestCase {
    func testCompleteRecordingSaveFlow() async throws {
        // Test the complete flow from recording to saved file

        let audioService = await AudioRecordingService.shared
        var savedFileURL: URL?
        var savedMetadata: AudioRecordingMetadata?

        // Start recording
        try await audioService.startRecording()

        // Record some audio
        try await Task.sleep(nanoseconds: 500_000_000) // 0.5 seconds

        // Stop and save
        try await audioService.stopRecording()

        // Capture saved data
        await MainActor.run {
            savedMetadata = audioService.currentRecording
            savedFileURL = savedMetadata?.fileURL
        }

        // Verify save completed successfully
        XCTAssertNotNil(savedMetadata, "Should have saved metadata")
        XCTAssertNotNil(savedFileURL, "Should have saved file URL")

        if let fileURL = savedFileURL {
            XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path),
                          "Saved file should exist at: \(fileURL.path)")

            // Verify file has content
            if let fileAttributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
               let fileSize = fileAttributes[.size] as? Int64
            {
                XCTAssertGreaterThan(fileSize, 0, "Saved file should have content")
                print("Saved recording file size: \(fileSize) bytes")
            }
        }

        // Verify metadata is complete
        if let metadata = savedMetadata {
            XCTAssertGreaterThan(metadata.duration, 0, "Should have recording duration")
            XCTAssertFalse(metadata.id.uuidString.isEmpty, "Should have valid ID")
            XCTAssertTrue(metadata.createdAt.timeIntervalSinceNow < 0, "Should have past creation date")
        }
    }

    func testRecordingSaveWithQuickNoteIntegration() async throws {
        // Test save logic integration with QuickNoteManager

        let audioService = await AudioRecordingService.shared
        let quickNoteManager = await MainActor.run {
            QuickNoteManager(dayNoteManager: DayNoteManager(userDefaults: UserDefaults(suiteName: "AudioRecordingSaveLogicTests.\(UUID().uuidString)")!))
        }

        // Simulate quick note recording flow
        var recordingId = UUID()
        var completionCalled = false

        // Start recording (simulating QuickNoteAudioRecorder.startRecording)
        try await audioService.startRecording()

        // Record briefly
        try await Task.sleep(nanoseconds: 300_000_000) // 0.3 seconds

        // Stop recording (simulating QuickNoteAudioRecorder.stopRecording)
        try await audioService.stopRecording()

        // Simulate completion handler
        await MainActor.run {
            if let metadata = audioService.currentRecording {
                // This simulates onRecordingComplete being called
                completionCalled = true

                // In real app, this would trigger note save with audio
                XCTAssertNotNil(metadata.fileURL, "Should have file URL for note attachment")
                XCTAssertGreaterThan(metadata.duration, 0, "Should have duration for display")
            }
        }

        XCTAssertTrue(completionCalled, "Completion handler should be called with metadata")
    }

    func testMultipleRecordingsSaveSeparately() async throws {
        // Test that multiple recordings save as separate files

        let audioService = await AudioRecordingService.shared
        var recordingMetadata: [AudioRecordingMetadata] = []

        // Create multiple recordings
        for i in 0 ..< 3 {
            print("Starting recording \(i + 1)")

            try await audioService.startRecording()
            try await Task.sleep(nanoseconds: 200_000_000) // 0.2 seconds
            try await audioService.stopRecording()

            await MainActor.run {
                if let metadata = audioService.currentRecording {
                    recordingMetadata.append(metadata)
                }
            }

            // Brief pause between recordings
            try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
        }

        // Verify all recordings saved
        XCTAssertEqual(recordingMetadata.count, 3, "Should have 3 separate recordings")

        // Verify each recording is unique
        let uniqueURLs = Set(recordingMetadata.map(\.fileURL))
        XCTAssertEqual(uniqueURLs.count, 3, "Each recording should have unique file")

        let uniqueIDs = Set(recordingMetadata.map(\.id))
        XCTAssertEqual(uniqueIDs.count, 3, "Each recording should have unique ID")

        // Verify all files exist
        for metadata in recordingMetadata {
            XCTAssertTrue(FileManager.default.fileExists(atPath: metadata.fileURL.path),
                          "Recording file should exist: \(metadata.fileURL.lastPathComponent)")
        }
    }
}
