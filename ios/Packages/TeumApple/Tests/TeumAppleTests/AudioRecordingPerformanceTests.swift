#if os(iOS)
    import TeumCore
    import Foundation
    @testable import TeumApple
    import XCTest

    final class AudioRecordingPerformanceTests: XCTestCase {
        /// Test that recording operations don't block the main thread for extended periods
        func testRecordingStartDoesNotBlockMainThread() async throws {
            let service = await AudioRecordingService.shared

            // Request permission first
            _ = await service.requestPermission()

            // Measure main thread responsiveness during recording start
            let expectation = XCTestExpectation(description: "Main thread remains responsive")

            // Start a timer to check main thread responsiveness
            var timerFireCount = 0
            let timer = Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { _ in
                timerFireCount += 1
            }

            // Start recording
            let startTime = Date()
            do {
                try await service.startRecording()
            } catch {
                // Permission might be denied in test environment
                if error as? AudioRecordingError != .permissionDenied {
                    XCTFail("Unexpected error: \(error)")
                }
            }
            let endTime = Date()

            // Stop timer after a short delay
            try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
            timer.invalidate()

            // Check that timer fired regularly (main thread wasn't blocked)
            // If main thread was blocked for 1 second, we'd see very few timer fires
            XCTAssertGreaterThan(timerFireCount, 5, "Main thread should have remained responsive")

            // Total operation should complete reasonably quickly
            let duration = endTime.timeIntervalSince(startTime)
            XCTAssertLessThan(duration, 0.5, "Start recording should complete quickly")

            expectation.fulfill()

            // Clean up
            if await service.isRecording {
                try await service.stopRecording()
            }

            await fulfillment(of: [expectation], timeout: 2.0)
        }

        /// Test that stop recording doesn't block main thread
        func testRecordingStopDoesNotBlockMainThread() async throws {
            let service = await AudioRecordingService.shared

            // Request permission and start recording first
            _ = await service.requestPermission()

            // Try to start recording (might fail due to permissions)
            do {
                try await service.startRecording()

                // Let it record for a moment
                try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

                // Measure stop recording performance
                let startTime = Date()
                try await service.stopRecording()
                let endTime = Date()

                let duration = endTime.timeIntervalSince(startTime)
                XCTAssertLessThan(duration, 0.3, "Stop recording should complete quickly")

            } catch {
                // Permission might be denied in test environment
                if error as? AudioRecordingError != .permissionDenied {
                    XCTFail("Unexpected error: \(error)")
                }
            }
        }

        /// Test that metadata operations happen in background
        func testMetadataOperationsAreAsync() async throws {
            let service = await AudioRecordingService.shared

            // Test that update operations return immediately
            let startTime = Date()
            service.updateTranscription(for: UUID(), transcription: "Test transcription with lots of text")
            service.associateWithNote(recordingId: UUID(), noteId: UUID())
            let endTime = Date()

            let duration = endTime.timeIntervalSince(startTime)
            XCTAssertLessThan(duration, 0.01, "Metadata operations should return immediately")
        }

        /// Test that delete operations are non-blocking
        func testDeleteOperationIsNonBlocking() async throws {
            let service = await AudioRecordingService.shared

            // Create a mock metadata
            let metadata = AudioRecordingMetadata(
                fileName: "test_recording.m4a",
                duration: 10.0,
                fileSize: 1000,
                fileURL: URL(fileURLWithPath: "/tmp/test_recording.m4a")
            )

            // Measure delete operation
            let startTime = Date()
            service.deleteRecording(metadata: metadata)
            let endTime = Date()

            let duration = endTime.timeIntervalSince(startTime)
            XCTAssertLessThan(duration, 0.01, "Delete operation should return immediately")
        }
    }
#endif
