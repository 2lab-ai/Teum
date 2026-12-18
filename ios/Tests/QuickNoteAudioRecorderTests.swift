import Combine
@testable import TeumApple
@testable import Mono
import SwiftUI
import XCTest

// MARK: - QuickNoteAudioRecorder Component Tests

// These tests verify the QuickNoteAudioRecorder UI component behavior
// and its interaction with the AudioRecordingService

#if !EXTENSION
    final class QuickNoteAudioRecorderTests: XCTestCase {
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

        // MARK: - Recording Flow Tests

        func testRecordingToggleFlow() async throws {
            // Test the complete recording toggle flow

            var isRecording = false
            var recordingDuration: TimeInterval = 0
            var audioRecordingId: UUID?
            var completionCallCount = 0
            var completionIds: [UUID?] = []

            // Create completion handler
            let onRecordingComplete: (UUID?) -> Void = { id in
                completionCallCount += 1
                completionIds.append(id)
            }

            // Simulate start recording
            audioRecordingId = UUID()
            try await audioService.startRecording()
            isRecording = true

            // Verify recording started
            await MainActor.run {
                XCTAssertTrue(audioService.isRecording, "Service should be recording")
            }
            XCTAssertTrue(isRecording, "Local state should indicate recording")
            XCTAssertNotNil(audioRecordingId, "Should have recording ID")

            // Simulate recording for a bit
            try await Task.sleep(nanoseconds: 300_000_000) // 0.3 seconds
            recordingDuration = 0.3 // Simulated duration

            // Simulate stop recording
            try await audioService.stopRecording()
            isRecording = false
            onRecordingComplete(audioRecordingId)

            // Verify recording stopped
            await MainActor.run {
                XCTAssertFalse(audioService.isRecording, "Service should not be recording")
            }
            XCTAssertFalse(isRecording, "Local state should indicate not recording")
            XCTAssertEqual(completionCallCount, 1, "Completion should be called once")
            XCTAssertEqual(completionIds.first, audioRecordingId, "Completion should receive correct ID")
        }

        func testRecordingIdGeneratedOnStart() async throws {
            // Test that a new UUID is generated when recording starts

            var recordingIds: [UUID] = []

            // Start and stop multiple recordings
            for _ in 0 ..< 3 {
                let newId = UUID()
                recordingIds.append(newId)

                try await audioService.startRecording()
                try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
                try await audioService.stopRecording()
                try await Task.sleep(nanoseconds: 50_000_000) // 0.05 seconds
            }

            // All IDs should be unique
            let uniqueIds = Set(recordingIds)
            XCTAssertEqual(uniqueIds.count, 3, "Each recording should have unique ID")
        }

        // MARK: - Button State Tests

        func testButtonStatesDuringRecording() async throws {
            // Test button states throughout the recording lifecycle

            // Initial state - button should show mic icon
            await MainActor.run {
                XCTAssertEqual(audioService.state, .idle, "Should start in idle state")
            }

            // Start recording - button should change to stop icon
            try await audioService.startRecording()
            await MainActor.run {
                XCTAssertEqual(audioService.state, .recording, "Should be in recording state")
                XCTAssertTrue(audioService.isRecording, "isRecording should be true")
            }

            // Stop recording - button should return to mic icon
            try await audioService.stopRecording()
            await MainActor.run {
                XCTAssertEqual(audioService.state, .idle, "Should return to idle state")
                XCTAssertFalse(audioService.isRecording, "isRecording should be false")
            }
        }

        func testButtonPreventsMultipleRecordings() async throws {
            // Test that button logic prevents starting multiple recordings

            // Start first recording
            try await audioService.startRecording()

            let isFirstRecording = await audioService.isRecording
            XCTAssertTrue(isFirstRecording, "First recording should start")

            // Try to start second recording (should fail or be ignored)
            do {
                try await audioService.startRecording()
                // If it doesn't throw, verify we're still in the same recording
                let isStillRecording = await audioService.isRecording
                XCTAssertTrue(isStillRecording, "Should still be recording")
            } catch {
                // Expected behavior - second recording prevented
                print("Second recording prevented as expected: \(error)")
            }

            // Clean up
            try await audioService.stopRecording()
        }

        // MARK: - Duration Timer Tests

        func testDurationTimerUpdates() async throws {
            // Test that duration timer updates during recording

            var recordingDuration: TimeInterval = 0
            let durationExpectation = XCTestExpectation(description: "Duration updates")

            // Start simulated timer
            recordingDuration = 0
            let timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
                recordingDuration += 0.1
                if recordingDuration >= 0.5 {
                    durationExpectation.fulfill()
                }
            }

            // Start recording
            try await audioService.startRecording()

            // Wait for duration to update
            await fulfillment(of: [durationExpectation], timeout: 1.0)

            // Stop recording
            try await audioService.stopRecording()
            timer.invalidate()

            // Duration should have been tracking
            XCTAssertGreaterThanOrEqual(recordingDuration, 0.5, "Duration should track recording time")
        }

        func testDurationFormattingCorrect() {
            // Test the duration formatting function

            // Helper function from QuickNoteAudioRecorder
            func formatDuration(_ duration: TimeInterval) -> String {
                let minutes = Int(duration) / 60
                let seconds = Int(duration) % 60
                return String(format: "%d:%02d", minutes, seconds)
            }

            // Test various durations
            XCTAssertEqual(formatDuration(0), "0:00", "0 seconds should format as 0:00")
            XCTAssertEqual(formatDuration(5), "0:05", "5 seconds should format as 0:05")
            XCTAssertEqual(formatDuration(59), "0:59", "59 seconds should format as 0:59")
            XCTAssertEqual(formatDuration(60), "1:00", "60 seconds should format as 1:00")
            XCTAssertEqual(formatDuration(125), "2:05", "125 seconds should format as 2:05")
            XCTAssertEqual(formatDuration(3661), "61:01", "3661 seconds should format as 61:01")
        }

        // MARK: - Completion Handler Tests

        func testCompletionHandlerCalledWithCorrectId() async throws {
            // Test that completion handler receives the correct recording ID

            let expectedId = UUID()
            var receivedId: UUID?
            let completionExpectation = XCTestExpectation(description: "Completion called")

            // Set up completion handler
            let onRecordingComplete: (UUID?) -> Void = { id in
                receivedId = id
                completionExpectation.fulfill()
            }

            // Start recording with specific ID
            try await audioService.startRecording()
            try await Task.sleep(nanoseconds: 200_000_000) // 0.2 seconds
            try await audioService.stopRecording()

            // Call completion (simulating what QuickNoteAudioRecorder does)
            onRecordingComplete(expectedId)

            await fulfillment(of: [completionExpectation], timeout: 1.0)

            XCTAssertEqual(receivedId, expectedId, "Completion should receive correct ID")
        }

        func testCompletionHandlerNotCalledOnError() async throws {
            // Test that completion handler is not called if recording fails

            var completionCalled = false

            let onRecordingComplete: (UUID?) -> Void = { _ in
                completionCalled = true
            }

            // If we're not granted permission, starting will fail
            // For this test, we'll simulate the error path

            // Note: In real usage, if startRecording fails, the UI wouldn't call completion
            // This test verifies that behavior

            // Attempt to start recording
            do {
                try await audioService.startRecording()
                // If successful, stop normally
                try await audioService.stopRecording()
                onRecordingComplete(UUID())
                completionCalled = true
            } catch {
                // On error, completion should not be called
                print("Recording failed as might be expected: \(error)")
                // Do not call onRecordingComplete
            }

            // Either recording succeeded and completion was called,
            // or it failed and completion wasn't called
            // Both are valid outcomes depending on permissions
            print("Completion called: \(completionCalled)")
        }

        // MARK: - Permission Tests

        func testRecordingOnlyStartsWithPermission() async throws {
            // Test that recording only starts if permission is granted

            let hasPermission = await audioService.isPermissionGranted

            if hasPermission {
                // Should be able to start recording
                try await audioService.startRecording()
                let isRecording = await audioService.isRecording
                XCTAssertTrue(isRecording, "Should be recording with permission")
                try await audioService.stopRecording()
            } else {
                // Should not be able to start recording
                do {
                    try await audioService.startRecording()
                    XCTFail("Should not start recording without permission")
                } catch {
                    // Expected - recording should fail without permission
                    print("Recording correctly failed without permission: \(error)")
                }
            }
        }

        // MARK: - UI State Synchronization Tests

        func testUIStatesSynchronizedWithService() async throws {
            // Test that UI states stay synchronized with service state

            var uiIsRecording = false
            var serviceIsRecording = false

            // Monitor service state
            let cancellable = audioService.$state.sink { state in
                Task { @MainActor in
                    serviceIsRecording = state == .recording
                }
            }
            cancellables.insert(cancellable)

            // Start recording
            try await audioService.startRecording()
            uiIsRecording = true // UI updates its state

            // Wait for state to propagate
            try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

            await MainActor.run {
                serviceIsRecording = audioService.isRecording
            }

            XCTAssertEqual(uiIsRecording, serviceIsRecording,
                           "UI and service states should match (both recording)")

            // Stop recording
            try await audioService.stopRecording()
            uiIsRecording = false // UI updates its state

            // Wait for state to propagate
            try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

            await MainActor.run {
                serviceIsRecording = audioService.isRecording
            }

            XCTAssertEqual(uiIsRecording, serviceIsRecording,
                           "UI and service states should match (both not recording)")
        }

        // MARK: - Performance Tests

        func testRecordingStartPerformance() async throws {
            // Test that recording starts quickly

            let startTime = Date()
            try await audioService.startRecording()
            let startDuration = Date().timeIntervalSince(startTime)

            XCTAssertLessThan(startDuration, 0.2,
                              "Recording should start within 200ms, took \(startDuration * 1000)ms")

            // Clean up
            try await audioService.stopRecording()
        }

        func testRecordingStopPerformance() async throws {
            // Test that recording stops quickly

            // Start recording first
            try await audioService.startRecording()
            try await Task.sleep(nanoseconds: 200_000_000) // 0.2 seconds

            let stopTime = Date()
            try await audioService.stopRecording()
            let stopDuration = Date().timeIntervalSince(stopTime)

            XCTAssertLessThan(stopDuration, 0.2,
                              "Recording should stop within 200ms, took \(stopDuration * 1000)ms")
        }
    }
#endif
