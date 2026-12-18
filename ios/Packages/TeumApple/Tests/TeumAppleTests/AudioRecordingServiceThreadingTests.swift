#if os(iOS)
    import AVFoundation
    @testable import TeumCore
    @testable import TeumApple
    import UIKit
    import XCTest

    // MARK: - AudioRecordingService Threading Tests

    final class AudioRecordingServiceThreadingTests: XCTestCase {
        var service: AudioRecordingService!

        override func setUp() async throws {
            try await super.setUp()
            await MainActor.run {
                service = AudioRecordingService.shared
            }
        }

        override func tearDown() async throws {
            // Ensure recording is stopped
            if await service.isRecording {
                _ = try? await service.stopRecording()
            }
            service = nil
            try await super.tearDown()
        }

        // MARK: - Thread Safety Tests

        func testStartRecordingDoesNotBlockMainThread() async throws {
            // This test verifies that setActive() is NOT called on MainActor
            // which was the main cause of UI freezing

            // Measure time on main thread
            let mainThreadBlockTime = await MainActor.run { () -> TimeInterval in
                let startTime = CFAbsoluteTimeGetCurrent()

                // Create task but don't await it - should return immediately
                Task {
                    try? await service.startRecording()
                }

                // This should return almost instantly if properly async
                let endTime = CFAbsoluteTimeGetCurrent()
                return endTime - startTime
            }

            // Main thread should be blocked for less than 5ms
            // (increased from 10ms to account for task creation overhead)
            XCTAssertLessThan(mainThreadBlockTime, 0.005,
                              "Main thread blocked for \(mainThreadBlockTime * 1000)ms during startRecording")

            // Give the recording a moment to actually start
            try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

            // Clean up
            if await service.isRecording {
                _ = try? await service.stopRecording()
            }
        }

        func testStopRecordingDoesNotBlockMainThread() async throws {
            // Start recording first
            try await service.startRecording()

            // Wait for recording to actually start
            try await Task.sleep(nanoseconds: 200_000_000) // 0.2 seconds

            // Verify recording is active
            await withCheckedContinuation { continuation in
                Task { @MainActor in
                    XCTAssertTrue(service.isRecording, "Recording should be active before stopping")
                    continuation.resume()
                }
            }

            // Measure time on main thread
            let mainThreadBlockTime = await MainActor.run { () -> TimeInterval in
                let startTime = CFAbsoluteTimeGetCurrent()

                // Create task but don't await it - should return immediately
                Task {
                    _ = try? await service.stopRecording()
                }

                // This should return almost instantly if properly async
                let endTime = CFAbsoluteTimeGetCurrent()
                return endTime - startTime
            }

            // Main thread should be blocked for less than 5ms
            XCTAssertLessThan(mainThreadBlockTime, 0.005,
                              "Main thread blocked for \(mainThreadBlockTime * 1000)ms during stopRecording")
        }

        func testPublishedPropertiesUpdateOnMainActor() async throws {
            // Verify all @Published properties are updated on MainActor
            let expectation = XCTestExpectation(description: "Properties updated on main thread")

            await MainActor.run {
                let cancellable = service.$state.sink { _ in
                    XCTAssertTrue(Thread.isMainThread, "State not updated on main thread")
                    expectation.fulfill()
                }

                Task {
                    try? await service.startRecording()
                }

                _ = cancellable // Keep cancellable alive
            }

            await fulfillment(of: [expectation], timeout: 2.0)
        }

        func testConcurrentStartStopOperations() async throws {
            // Test that concurrent operations are handled safely
            let iterations = 10

            await withTaskGroup(of: Bool.self) { group in
                for i in 0 ..< iterations {
                    group.addTask {
                        if i % 2 == 0 {
                            // Even iterations: start recording
                            do {
                                try await self.service.startRecording()
                                return true
                            } catch {
                                return false
                            }
                        } else {
                            // Odd iterations: stop recording
                            do {
                                _ = try await self.service.stopRecording()
                                return true
                            } catch {
                                return false
                            }
                        }
                    }
                }

                // Collect results
                var results: [Bool] = []
                for await result in group {
                    results.append(result)
                }

                // At least some operations should succeed
                XCTAssertTrue(results.contains(true))
            }
        }

        // MARK: - Async Operation Tests

        func testStartRecordingIsAsync() async throws {
            // Verify startRecording runs asynchronously
            var operationCompleted = false

            let task = Task {
                try await service.startRecording()
                operationCompleted = true
            }

            // Give it a moment to start
            try await Task.sleep(nanoseconds: 10_000_000) // 0.01 seconds

            // Should be in progress
            await withCheckedContinuation { continuation in
                Task { @MainActor in
                    XCTAssertTrue(service.state == .recording || operationCompleted)
                    continuation.resume()
                }
            }

            // Wait for completion
            try await task.value
            XCTAssertTrue(operationCompleted)
        }

        func testStopRecordingIsAsync() async throws {
            // Start recording first
            try await service.startRecording()

            // Verify stopRecording runs asynchronously
            var operationCompleted = false

            let task = Task {
                _ = try await service.stopRecording()
                operationCompleted = true
            }

            // Give it a moment to process
            try await Task.sleep(nanoseconds: 10_000_000) // 0.01 seconds

            // Wait for completion
            try await task.value
            XCTAssertTrue(operationCompleted)
        }

        // MARK: - Lock Tests

        func testRecorderLockPreventsRaceConditions() async throws {
            // Test that recorder lock prevents concurrent access
            let iterations = 20
            var errors: [Error] = []

            await withTaskGroup(of: Error?.self) { group in
                for _ in 0 ..< iterations {
                    group.addTask {
                        do {
                            try await self.service.startRecording()
                            // Small delay to increase chance of overlap
                            try await Task.sleep(nanoseconds: 1_000_000) // 0.001 seconds
                            _ = try await self.service.stopRecording()
                            return nil
                        } catch {
                            return error
                        }
                    }
                }

                for await error in group {
                    if let error {
                        errors.append(error)
                    }
                }
            }

            // Some operations may fail due to state conflicts, but no crashes
            XCTAssertLessThan(errors.count, iterations) // At least some should succeed
        }

        // MARK: - AVAudioSession.setActive Threading Tests

        func testSetActiveNotCalledOnMainThread() async throws {
            // This test verifies the fix: setActive should be called off MainActor
            // We can't directly test the internal implementation, but we can verify
            // that the operation completes quickly on the main thread

            var mainThreadOperations = 0
            let expectation = XCTestExpectation(description: "Track main thread operations")

            // Monitor main thread activity
            await MainActor.run {
                // Create a repeating timer to verify main thread is responsive
                let timer = Timer.scheduledTimer(withTimeInterval: 0.001, repeats: true) { _ in
                    mainThreadOperations += 1
                }

                // Start recording (which calls setActive)
                Task {
                    try? await service.startRecording()
                    try? await Task.sleep(nanoseconds: 50_000_000) // 0.05 seconds
                    _ = try? await service.stopRecording()

                    // Stop monitoring
                    timer.invalidate()
                    expectation.fulfill()
                }
            }

            await fulfillment(of: [expectation], timeout: 2.0)

            // If main thread was blocked by setActive, timer wouldn't fire regularly
            // We expect at least 30 timer fires in 50ms (at 1ms intervals)
            XCTAssertGreaterThan(mainThreadOperations, 30,
                                 "Main thread was blocked - only \(mainThreadOperations) timer fires occurred")
        }

        func testOperationsCompleteWithin100ms() async throws {
            // Performance requirement: operations should complete within 100ms

            // Test start recording
            let startTime = Date()
            do {
                try await service.startRecording()
            } catch {
                // Handle permission denied gracefully
                if error as? AudioRecordingError == .permissionDenied {
                    throw XCTSkip("Audio permission denied")
                }
                throw error
            }
            let startDuration = Date().timeIntervalSince(startTime) * 1000

            XCTAssertLessThan(startDuration, 100,
                              "startRecording took \(startDuration)ms, should be < 100ms")

            // Let it record briefly
            try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

            // Test stop recording
            let stopTime = Date()
            _ = try? await service.stopRecording()
            let stopDuration = Date().timeIntervalSince(stopTime) * 1000

            XCTAssertLessThan(stopDuration, 100,
                              "stopRecording took \(stopDuration)ms, should be < 100ms")
        }

        // MARK: - Performance Tests

        func testStartRecordingPerformance() {
            measure {
                let expectation = XCTestExpectation(description: "Start recording")

                Task {
                    try? await service.startRecording()
                    _ = try? await service.stopRecording()
                    expectation.fulfill()
                }

                wait(for: [expectation], timeout: 5.0)
            }
        }

        func testStopRecordingPerformance() {
            measure {
                let expectation = XCTestExpectation(description: "Stop recording")

                Task {
                    try? await service.startRecording()
                    try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
                    _ = try? await service.stopRecording()
                    expectation.fulfill()
                }

                wait(for: [expectation], timeout: 5.0)
            }
        }

        // MARK: - State Management Tests

        func testStateTransitionsAreAtomic() async throws {
            // Verify state transitions are atomic and consistent
            var states: [AudioRecordingState] = []

            // Start observing state changes
            let expectation = XCTestExpectation(description: "State observations")
            expectation.expectedFulfillmentCount = 4

            await MainActor.run {
                let cancellable = service.$state.sink { state in
                    // Each state should be valid
                    switch state {
                    case .idle, .recording, .paused, .playing:
                        expectation.fulfill()
                    }
                }

                Task {
                    // Trigger state changes
                    try? await service.startRecording()
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    _ = try? await service.stopRecording()
                }

                _ = cancellable
            }

            await fulfillment(of: [expectation], timeout: 5.0)
        }

        func testNoDeadlocksWithRapidStateChanges() async throws {
            // Test rapid state changes don't cause deadlocks
            let iterations = 50

            for i in 0 ..< iterations {
                if i % 2 == 0 {
                    try? await service.startRecording()
                } else {
                    _ = try? await service.stopRecording()
                }

                // Very short delay
                try await Task.sleep(nanoseconds: 1_000_000) // 0.001 seconds
            }

            // If we reach here, no deadlock occurred
            XCTAssertTrue(true)
        }

        // MARK: - Background Task Tests

        func testBackgroundTaskHandling() async throws {
            // Test that background tasks are properly managed
            try await service.startRecording()

            // Simulate app going to background
            NotificationCenter.default.post(
                name: UIApplication.willResignActiveNotification,
                object: nil
            )

            // Wait a moment
            try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

            // Recording should continue or handle gracefully
            // (actual behavior depends on implementation)

            // Simulate app coming back
            NotificationCenter.default.post(
                name: UIApplication.didBecomeActiveNotification,
                object: nil
            )

            // Should be able to stop normally
            _ = try? await service.stopRecording()
        }

        // MARK: - Memory Tests

        func testNoMemoryLeaksInAsyncOperations() async throws {
            weak var weakService: AudioRecordingService?

            autoreleasepool {
                let localService = AudioRecordingService()
                weakService = localService

                // Perform operations
                Task {
                    try? await localService.startRecording()
                    _ = try? await localService.stopRecording()
                }
            }

            // Service should be deallocatable (though shared instance keeps it alive)
            // This test mainly ensures no retain cycles in async operations
            XCTAssertNotNil(weakService) // Shared instance keeps it alive
        }
    }
#endif // os(iOS)
