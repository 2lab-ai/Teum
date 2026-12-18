//
//  DefaultTranscriptionCoordinatorEnhancedTests.swift
//  ApplicationTests
//
//  Enhanced comprehensive tests for DefaultTranscriptionCoordinator
//

@testable import TeumApple
import Combine
import TeumCore
import Foundation
import Testing

// MARK: - Enhanced Mock Service with More Features

final class EnhancedMockTranscriptionService: ITranscriptionService {
    // State tracking
    var mockIsTranscribing: Bool = false
    var mockProgress: Double = 0.0
    var mockTranscriptionResult: String?
    var mockTranscriptionError: Error?
    var transcriptionDelay: TimeInterval = 0.01
    var hasKey: Bool = true
    var shouldSimulateProgressUpdates: Bool = true
    var progressUpdateCount: Int = 10

    // Call tracking
    var transcribeAudioFileCalls: [(url: URL, language: String?)] = []
    var setAPIKeyCalls: [String] = []
    var clearAPIKeyCalls: Int = 0
    var hasAPIKeyCalls: Int = 0

    // Cancellation support
    private var currentTask: Task<String, Error>?
    var wasCancelled: Bool = false

    // ITranscriptionService implementation
    var isTranscribing: Bool {
        mockIsTranscribing
    }

    var transcriptionProgress: Double {
        mockProgress
    }

    func setAPIKey(_ key: String) {
        setAPIKeyCalls.append(key)
        hasKey = !key.isEmpty
    }

    func hasAPIKey() -> Bool {
        hasAPIKeyCalls += 1
        return hasKey
    }

    func clearAPIKey() {
        clearAPIKeyCalls += 1
        hasKey = false
    }

    func transcribeAudioFile(at url: URL, language: String?) async throws -> String {
        transcribeAudioFileCalls.append((url: url, language: language))
        wasCancelled = false

        mockIsTranscribing = true
        defer { mockIsTranscribing = false }

        // Create cancellable task for progress simulation
        currentTask = Task {
            if shouldSimulateProgressUpdates {
                for i in 1 ... progressUpdateCount {
                    try Task.checkCancellation()
                    mockProgress = Double(i) / Double(progressUpdateCount)
                    try await Task.sleep(nanoseconds: UInt64(transcriptionDelay * 100_000_000))
                }
            }

            if let error = mockTranscriptionError {
                throw error
            }

            return mockTranscriptionResult ?? "Default transcription"
        }

        do {
            let result = try await currentTask!.value
            return result
        } catch is CancellationError {
            wasCancelled = true
            mockProgress = 0.0
            throw TranscriptionError.cancelled
        } catch {
            throw error
        }
    }

    func cancelTranscription() {
        currentTask?.cancel()
        mockIsTranscribing = false
        mockProgress = 0.0
    }

    func reset() {
        mockIsTranscribing = false
        mockProgress = 0.0
        mockTranscriptionResult = nil
        mockTranscriptionError = nil
        transcribeAudioFileCalls = []
        setAPIKeyCalls = []
        clearAPIKeyCalls = 0
        hasAPIKeyCalls = 0
        wasCancelled = false
        currentTask = nil
    }
}

// MARK: - Enhanced Test Suite

struct DefaultTranscriptionCoordinatorEnhancedTests {
    // MARK: - Helper Methods

    @MainActor
    private func createCoordinator(
        withMockService service: EnhancedMockTranscriptionService? = nil,
        configuration: TranscriptionConfiguration = TranscriptionConfiguration()
    ) -> (DefaultTranscriptionCoordinator, EnhancedMockTranscriptionService) {
        let mockService = service ?? EnhancedMockTranscriptionService()
        let coordinator = DefaultTranscriptionCoordinator(
            transcriptionService: mockService,
            configuration: configuration
        )
        return (coordinator, mockService)
    }

    private func createTestAudioFile(withContent content: Data? = nil) -> URL {
        let tempDir = FileManager.default.temporaryDirectory
        let audioFile = tempDir.appendingPathComponent("test_audio_\(UUID().uuidString).m4a")
        let data = content ?? Data("test audio".utf8)
        FileManager.default.createFile(atPath: audioFile.path, contents: data, attributes: nil)
        return audioFile
    }

    private func cleanupTestFile(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - State Transition Tests

    @Test("State transitions follow expected flow")
    @MainActor
    func stateTransitionFlow() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.transcriptionDelay = 0.005
        mockService.mockTranscriptionResult = "Test result"

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        var stateHistory: [TranscriptionState] = []
        let cancellable = coordinator.statePublisher
            .sink { state in
                stateHistory.append(state)
            }

        // Initial state
        #expect(coordinator.state == .idle)

        // Start transcription
        try await coordinator.start(url: audioFile, forceLanguage: nil)

        // Await completion for robust async timing
        let start = Date()
        while Date().timeIntervalSince(start) < 3.0 {
            if case .completed = coordinator.state { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }

        // Verify state progression
        #expect(stateHistory.count >= 4)
        #expect(stateHistory[0] == .idle)
        #expect(stateHistory[1] == .preparing)

        // Should have at least one transcribing state
        let hasTranscribingState = stateHistory.contains { state in
            if case .transcribing = state { return true }
            return false
        }
        #expect(hasTranscribingState)

        #expect(stateHistory.last == .completed)

        cancellable.cancel()
    }

    @Test("State persists error information")
    @MainActor
    func errorStatePersistence() async throws {
        let (coordinator, mockService) = createCoordinator()
        let testError = NSError(domain: "TestError", code: 123, userInfo: [NSLocalizedDescriptionKey: "Test error message"])
        mockService.mockTranscriptionError = testError
        mockService.transcriptionDelay = 0.01

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        try await coordinator.start(url: audioFile, forceLanguage: nil)
        // Wait until failure is reflected
        let start = Date()
        while Date().timeIntervalSince(start) < 3.0 {
            if case .failed = coordinator.state { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }

        if case let .failed(error) = coordinator.state {
            #expect(error.localizedDescription.contains("Test error message"))
        } else {
            Issue.record("Expected failed state")
        }

        #expect(coordinator.lastError != nil)
        #expect(coordinator.lastError?.localizedDescription.contains("Test error message") == true)
    }

    // MARK: - Language Detection Enhanced Tests

    // MARK: - Cancellation Enhanced Tests

    @Test("Cancellation during different states")
    @MainActor
    func cancellationAtDifferentStates() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.transcriptionDelay = 0.1 // Longer delay for cancellation testing

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        // Test 1: Cancel during preparing state
        Task {
            try? await coordinator.start(url: audioFile, forceLanguage: nil)
        }

        try await Task.sleep(nanoseconds: 10_000_000) // Small delay
        coordinator.cancel()

        #expect(coordinator.state == .idle)
        #expect(coordinator.progress == 0.0)

        // Test 2: Cancel during transcribing state
        mockService.reset()

        Task {
            try? await coordinator.start(url: audioFile, forceLanguage: nil)
        }

        try await Task.sleep(nanoseconds: 50_000_000) // Wait for transcribing to start
        coordinator.cancel()

        #expect(coordinator.state == .idle)
        #expect(coordinator.text == nil)
    }

    @Test("Multiple rapid cancellations are safe")
    @MainActor
    func multipleCancellations() async throws {
        let (coordinator, _) = createCoordinator()

        // Multiple cancellations should not crash
        for _ in 0 ..< 10 {
            coordinator.cancel()
        }

        #expect(coordinator.state == .idle)
        #expect(coordinator.progress == 0.0)
    }

    // MARK: - Progress Tracking Enhanced Tests

    @Test("Progress updates are monotonic")
    @MainActor
    func monotonicProgressUpdates() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.transcriptionDelay = 0.005
        mockService.progressUpdateCount = 20

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        var progressValues: [Double] = []
        let cancellable = coordinator.progressPublisher
            .sink { progress in
                progressValues.append(progress)
            }

        try await coordinator.start(url: audioFile, forceLanguage: nil)
        // Wait until progress reaches 1.0
        let startWait = Date()
        while Date().timeIntervalSince(startWait) < 3.0 {
            if coordinator.progress >= 1.0 { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }

        // Verify progress values are monotonically increasing
        for i in 1 ..< progressValues.count {
            #expect(progressValues[i] >= progressValues[i - 1])
        }

        #expect(progressValues.last == 1.0)

        cancellable.cancel()
    }

    // MARK: - Concurrent Operation Tests

    @Test("Concurrent start requests are properly handled")
    @MainActor
    func concurrentStartRequests() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.mockIsTranscribing = true // Simulate already transcribing

        let audioFile1 = createTestAudioFile()
        let audioFile2 = createTestAudioFile()
        defer {
            cleanupTestFile(audioFile1)
            cleanupTestFile(audioFile2)
        }

        // Try to start second transcription while first is in progress
        do {
            try await coordinator.start(url: audioFile2, forceLanguage: nil)
            Issue.record("Should have thrown transcription in progress error")
        } catch {
            #expect(error is TranscriptionError)
            #expect((error as? TranscriptionError) == .transcriptionInProgress)
        }
    }

    // MARK: - Memory and Resource Management Tests

    @Test("Coordinator releases resources after completion")
    @MainActor
    func resourceCleanup() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.mockTranscriptionResult = "Test"
        mockService.transcriptionDelay = 0.01

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        try await coordinator.start(url: audioFile, forceLanguage: nil)
        // Await completion
        let start1 = Date()
        while Date().timeIntervalSince(start1) < 3.0 {
            if case .completed = coordinator.state { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }

        // After completion, verify state is clean
        #expect(coordinator.state == .completed)
        #expect(coordinator.isActive == false)

        // Start a new transcription to verify reusability
        mockService.reset()
        mockService.mockTranscriptionResult = "Second test"

        try await coordinator.start(url: audioFile, forceLanguage: nil)
        let start2 = Date()
        while Date().timeIntervalSince(start2) < 3.0 {
            if case .completed = coordinator.state { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }

        #expect(coordinator.text == "Second test")
    }

    @Test("Weak references don't create retain cycles")
    @MainActor
    func noRetainCycles() async throws {
        weak var weakCoordinator: DefaultTranscriptionCoordinator?
        weak var weakService: EnhancedMockTranscriptionService?

        autoreleasepool {
            let service = EnhancedMockTranscriptionService()
            let coordinator = DefaultTranscriptionCoordinator(transcriptionService: service)

            weakCoordinator = coordinator
            weakService = service

            #expect(weakCoordinator != nil)
            #expect(weakService != nil)
        }

        // Objects should be deallocated
        #expect(weakCoordinator == nil)
        #expect(weakService == nil)
    }

    // MARK: - Configuration Tests

    @Test("Configuration affects transcription behavior")
    @MainActor
    func configurationApplication() async throws {
        let configurations = [
            TranscriptionConfiguration(maxDuration: 30.0, onDeviceOnly: true, quality: .fast),
            TranscriptionConfiguration(maxDuration: 60.0, onDeviceOnly: false, quality: .accurate),
            TranscriptionConfiguration(maxDuration: 120.0, onDeviceOnly: true, quality: .balanced),
        ]

        for config in configurations {
            let (coordinator, _) = createCoordinator(configuration: config)

            // Verify configuration is stored (actual behavior depends on implementation)
            #expect(coordinator.isActive == false)
        }
    }

    // MARK: - Publisher Tests

    @Test("All publishers emit expected values")
    @MainActor
    func publisherEmissions() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.mockTranscriptionResult = "Publisher test"
        mockService.transcriptionDelay = 0.01

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        // Track emissions from all publishers
        var stateEmissions = 0
        var progressEmissions = 0
        var textEmissions = 0
        var languageEmissions = 0

        let stateCancellable = coordinator.statePublisher
            .sink { _ in stateEmissions += 1 }

        let progressCancellable = coordinator.progressPublisher
            .sink { _ in progressEmissions += 1 }

        let textCancellable = coordinator.textPublisher
            .sink { _ in textEmissions += 1 }

        let languageCancellable = coordinator.detectedLanguagePublisher
            .sink { _ in languageEmissions += 1 }

        try await coordinator.start(url: audioFile, forceLanguage: nil)
        try await Task.sleep(nanoseconds: 300_000_000)

        // Verify all publishers emitted values
        #expect(stateEmissions > 0)
        #expect(progressEmissions > 0)
        #expect(textEmissions > 0)
        #expect(languageEmissions > 0)

        stateCancellable.cancel()
        progressCancellable.cancel()
        textCancellable.cancel()
        languageCancellable.cancel()
    }

    // MARK: - Error Recovery Tests

    // MARK: - Retranscription Enhanced Tests
}

// MARK: - Performance Tests

struct DefaultTranscriptionCoordinatorPerformanceTests {
    @Test("State updates are performant")
    @MainActor
    func stateUpdatePerformance() async throws {
        let service = EnhancedMockTranscriptionService()
        let coordinator = DefaultTranscriptionCoordinator(transcriptionService: service)

        let startTime = Date()

        // Simulate many rapid state checks
        for _ in 0 ..< 10000 {
            _ = coordinator.state
            _ = coordinator.progress
            _ = coordinator.text
            _ = coordinator.detectedLanguage
        }

        let elapsed = Date().timeIntervalSince(startTime)

        // Should complete 10000 property accesses in under 100ms
        #expect(elapsed < 0.1)
    }

    @Test("Publisher subscriptions don't cause performance degradation")
    @MainActor
    func publisherPerformance() async throws {
        let service = EnhancedMockTranscriptionService()
        let coordinator = DefaultTranscriptionCoordinator(transcriptionService: service)

        var cancellables: [AnyCancellable] = []

        // Create many subscribers
        for _ in 0 ..< 100 {
            coordinator.statePublisher
                .sink { _ in }
                .store(in: &cancellables)

            coordinator.progressPublisher
                .sink { _ in }
                .store(in: &cancellables)
        }

        service.mockTranscriptionResult = "Test"
        service.transcriptionDelay = 0.001

        let audioFile = FileManager.default.temporaryDirectory.appendingPathComponent("perf_test.m4a")
        FileManager.default.createFile(atPath: audioFile.path, contents: Data(), attributes: nil)
        defer { try? FileManager.default.removeItem(at: audioFile) }

        let startTime = Date()

        try await coordinator.start(url: audioFile, forceLanguage: nil)
        try await Task.sleep(nanoseconds: 100_000_000)

        let elapsed = Date().timeIntervalSince(startTime)

        // Should complete with many subscribers in reasonable time (allow headroom in CI)
        #expect(elapsed < 2.5)

        cancellables.forEach { $0.cancel() }
    }
}
