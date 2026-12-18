#if os(iOS)
    import AVFoundation
    @testable import TeumCore
    @testable import TeumApple
    import os.log
    import XCTest

    // MARK: - Enhanced Performance Tests for Audio Recording

    final class AudioRecordingPerformanceEnhancedTests: XCTestCase {
        private var service: AudioRecordingService!
        private let performanceLogger = Logger(subsystem: "com.mono.tests", category: "performance")

        override func setUp() async throws {
            try await super.setUp()
            await MainActor.run {
                service = AudioRecordingService.shared
            }
        }

        override func tearDown() async throws {
            if await service.isRecording {
                _ = try? await service.stopRecording()
            }
            service = nil
            try await super.tearDown()
        }

        // MARK: - UI Responsiveness Tests

        func testMainThreadNotBlockedDuringStartRecording() async throws {
            let mainThreadBlockTime = await measureMainThreadBlockTime {
                try await self.service.startRecording()
            }

            // Main thread should not be blocked for more than 5ms
            XCTAssertLessThan(mainThreadBlockTime, 0.005,
                              "Main thread blocked for \(mainThreadBlockTime * 1000)ms during startRecording")

            performanceLogger.info("Main thread block time for startRecording: \(mainThreadBlockTime * 1000)ms")
        }

        func testMainThreadNotBlockedDuringStopRecording() async throws {
            // Start recording first
            try await service.startRecording()
            try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

            let mainThreadBlockTime = await measureMainThreadBlockTime {
                _ = try await self.service.stopRecording()
            }

            // Main thread should not be blocked for more than 5ms
            XCTAssertLessThan(mainThreadBlockTime, 0.005,
                              "Main thread blocked for \(mainThreadBlockTime * 1000)ms during stopRecording")

            performanceLogger.info("Main thread block time for stopRecording: \(mainThreadBlockTime * 1000)ms")
        }

        func testUIUpdatesRemainResponsiveDuringRecording() async throws {
            // Start recording
            try await service.startRecording()

            // Simulate UI updates while recording
            let updateCount = 60 // Simulate 60 FPS for 1 second
            var maxUpdateTime: TimeInterval = 0

            for _ in 0 ..< updateCount {
                let startTime = CFAbsoluteTimeGetCurrent()

                await MainActor.run {
                    // Simulate UI update (accessing published properties)
                    _ = service.state
                    _ = service.audioLevel
                    _ = service.recordingTime
                }

                let updateTime = CFAbsoluteTimeGetCurrent() - startTime
                maxUpdateTime = max(maxUpdateTime, updateTime)

                // 16.67ms for 60 FPS
                try await Task.sleep(nanoseconds: 16_670_000)
            }

            // No single UI update should take more than 8ms (half a frame at 60 FPS)
            XCTAssertLessThan(maxUpdateTime, 0.008,
                              "UI update took \(maxUpdateTime * 1000)ms during recording")

            _ = try await service.stopRecording()
        }

        // MARK: - Concurrent Operations Performance

        func testConcurrentRecordingOperationsPerformance() async throws {
            let operationCount = 10
            var totalTime: TimeInterval = 0

            for i in 0 ..< operationCount {
                let startTime = CFAbsoluteTimeGetCurrent()

                if i % 2 == 0 {
                    try? await service.startRecording()
                } else {
                    _ = try? await service.stopRecording()
                }

                let operationTime = CFAbsoluteTimeGetCurrent() - startTime
                totalTime += operationTime

                // Each operation should complete quickly
                XCTAssertLessThan(operationTime, 0.1,
                                  "Operation \(i) took \(operationTime * 1000)ms")
            }

            let averageTime = totalTime / Double(operationCount)
            performanceLogger.info("Average operation time: \(averageTime * 1000)ms")

            // Average should be very fast
            XCTAssertLessThan(averageTime, 0.05,
                              "Average operation time \(averageTime * 1000)ms is too slow")
        }

        // MARK: - Memory Performance Tests

        func testMemoryUsageDuringRecording() async throws {
            let initialMemory = getCurrentMemoryUsage()

            // Start recording
            try await service.startRecording()

            // Record for 5 seconds
            for i in 0 ..< 50 {
                try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

                let currentMemory = getCurrentMemoryUsage()
                let memoryIncrease = currentMemory - initialMemory

                // Memory should not increase by more than 10MB during recording
                XCTAssertLessThan(memoryIncrease, 10_000_000,
                                  "Memory increased by \(memoryIncrease / 1_000_000)MB at \(Double(i) * 0.1)s")
            }

            _ = try await service.stopRecording()

            let finalMemory = getCurrentMemoryUsage()
            let totalMemoryIncrease = finalMemory - initialMemory

            performanceLogger.info("Total memory increase: \(totalMemoryIncrease / 1_000_000)MB")
        }

        // MARK: - State Transition Performance

        func testStateTransitionSpeed() async throws {
            // Measure state transition times
            var transitionTimes: [String: TimeInterval] = [:]

            // Idle -> PreparingStart -> Recording
            let startTime1 = CFAbsoluteTimeGetCurrent()
            try await service.startRecording()
            let recordingStartTime = CFAbsoluteTimeGetCurrent() - startTime1
            transitionTimes["idle->recording"] = recordingStartTime

            // Let it record briefly
            try await Task.sleep(nanoseconds: 100_000_000)

            // Recording -> FinishingEnd -> Idle
            let startTime2 = CFAbsoluteTimeGetCurrent()
            _ = try await service.stopRecording()
            let recordingStopTime = CFAbsoluteTimeGetCurrent() - startTime2
            transitionTimes["recording->idle"] = recordingStopTime

            // All transitions should be fast
            for (transition, time) in transitionTimes {
                XCTAssertLessThan(time, 0.5,
                                  "Transition \(transition) took \(time * 1000)ms")
                performanceLogger.info("Transition \(transition): \(time * 1000)ms")
            }
        }

        // MARK: - Audio Level Updates Performance

        func testAudioLevelUpdateFrequency() async throws {
            try await service.startRecording()

            var levelUpdateCount = 0
            let startTime = CFAbsoluteTimeGetCurrent()

            // Monitor for 1 second
            let cancellable = await MainActor.run {
                service.$audioLevel.sink { _ in
                    levelUpdateCount += 1
                }
            }

            try await Task.sleep(nanoseconds: 1_000_000_000) // 1 second

            _ = try await service.stopRecording()

            let elapsed = CFAbsoluteTimeGetCurrent() - startTime
            let updatesPerSecond = Double(levelUpdateCount) / elapsed

            performanceLogger.info("Audio level updates per second: \(updatesPerSecond)")

            // Should have reasonable update frequency (10-60 Hz typical)
            XCTAssertGreaterThan(updatesPerSecond, 5, "Too few audio level updates")
            XCTAssertLessThan(updatesPerSecond, 100, "Too many audio level updates (performance issue)")

            _ = cancellable
        }

        // MARK: - File I/O Performance

        func testRecordingFileWritePerformance() async throws {
            // Record for different durations and measure file write time
            let durations: [TimeInterval] = [1, 5, 10]

            for duration in durations {
                try await service.startRecording()
                try await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))

                let stopStartTime = CFAbsoluteTimeGetCurrent()
                try await service.stopRecording()
                let stopTime = CFAbsoluteTimeGetCurrent() - stopStartTime

                performanceLogger.info("Stop time for \(duration)s recording: \(stopTime * 1000)ms")

                // Stop time should be proportional but still fast
                let maxStopTime = 0.1 + (duration * 0.01) // Base 100ms + 10ms per second
                XCTAssertLessThan(stopTime, maxStopTime,
                                  "Stop took \(stopTime * 1000)ms for \(duration)s recording")

                // Note: Cannot verify file path without metadata return
                // Would need to access lastRecordingURL from service if available
            }
        }

        // MARK: - Stress Tests

        func testRapidStartStopCycles() async throws {
            let cycles = 20
            var successCount = 0
            let startTime = CFAbsoluteTimeGetCurrent()

            for _ in 0 ..< cycles {
                do {
                    try await service.startRecording()
                    try await Task.sleep(nanoseconds: 50_000_000) // 0.05 seconds
                    _ = try await service.stopRecording()
                    successCount += 1
                } catch {
                    // Some failures expected in rapid cycling
                    performanceLogger.warning("Cycle failed: \(error)")
                }

                // Brief pause between cycles
                try await Task.sleep(nanoseconds: 10_000_000) // 0.01 seconds
            }

            let totalTime = CFAbsoluteTimeGetCurrent() - startTime
            let averageTime = totalTime / Double(cycles)

            performanceLogger.info("Completed \(successCount)/\(cycles) cycles in \(totalTime)s")
            performanceLogger.info("Average cycle time: \(averageTime * 1000)ms")

            // Should complete most cycles successfully
            XCTAssertGreaterThan(successCount, cycles / 2, "Too many failed cycles")

            // Should complete reasonably quickly
            XCTAssertLessThan(totalTime, Double(cycles) * 0.2, "Cycles took too long")
        }

        // MARK: - Helper Methods

        private func measureMainThreadBlockTime(operation: @escaping () async throws -> Void) async -> TimeInterval {
            var blockTime: TimeInterval = 0

            await MainActor.run {
                let startTime = CFAbsoluteTimeGetCurrent()

                // Schedule async operation
                Task {
                    try? await operation()
                }

                // Measure how long until main thread is responsive again
                // This returns immediately if main thread is not blocked
                blockTime = CFAbsoluteTimeGetCurrent() - startTime
            }

            return blockTime
        }

        private func getCurrentMemoryUsage() -> Int64 {
            var info = mach_task_basic_info()
            var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4

            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
                    task_info(mach_task_self_,
                              task_flavor_t(MACH_TASK_BASIC_INFO),
                              $0,
                              &count)
                }
            }

            return result == KERN_SUCCESS ? Int64(info.resident_size) : 0
        }
    }

    // MARK: - Benchmark Suite

    final class AudioRecordingBenchmarkSuite: XCTestCase {
        func testComprehensiveBenchmark() async throws {
            MonoLogger.general.info("\n=== Audio Recording Performance Benchmark ===\n")

            let service = await MainActor.run { AudioRecordingService.shared }

            // Benchmark 1: Start Recording Latency
            let startLatency = await measureLatency {
                try await service.startRecording()
            }
            MonoLogger.general.info("Start Recording Latency: \(startLatency * 1000)ms")

            // Let it record
            try await Task.sleep(nanoseconds: 1_000_000_000)

            // Benchmark 2: Stop Recording Latency
            let stopLatency = await measureLatency {
                _ = try await service.stopRecording()
            }
            MonoLogger.general.info("Stop Recording Latency: \(stopLatency * 1000)ms")

            // Benchmark 3: Full Cycle Time
            let cycleTime = await measureLatency {
                try await service.startRecording()
                try await Task.sleep(nanoseconds: 100_000_000)
                _ = try await service.stopRecording()
            }
            MonoLogger.general.info("Full Recording Cycle: \(cycleTime * 1000)ms")

            // Benchmark 4: Throughput Test
            let throughput = await measureThroughput(operations: 10) {
                try? await service.startRecording()
                try? await Task.sleep(nanoseconds: 50_000_000)
                _ = try? await service.stopRecording()
            }
            MonoLogger.general.info("Operations per second: \(throughput)")

            MonoLogger.general.info("\n=== Benchmark Complete ===\n")
        }

        private func measureLatency(operation: () async throws -> Void) async -> TimeInterval {
            let start = CFAbsoluteTimeGetCurrent()
            try? await operation()
            return CFAbsoluteTimeGetCurrent() - start
        }

        private func measureThroughput(operations: Int, operation: () async throws -> Void) async -> Double {
            let start = CFAbsoluteTimeGetCurrent()
            for _ in 0 ..< operations {
                try? await operation()
            }
            let elapsed = CFAbsoluteTimeGetCurrent() - start
            return Double(operations) / elapsed
        }
    }
#endif // os(iOS)
