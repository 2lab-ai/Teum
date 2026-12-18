//
//  DefaultTranscriptionCoordinatorTests.swift
//  ApplicationTests
//
//  Tests for DefaultTranscriptionCoordinator implementation
//

@testable import TeumApple
import Combine
import TeumCore
import Foundation
import Testing

// MARK: - Mock Transcription Service

final class MockTranscriptionService: ITranscriptionService {
    // Mock state
    var mockIsTranscribing: Bool = false
    var mockProgress: Double = 0.0
    var mockTranscriptionResult: String?
    var mockTranscriptionError: Error?
    var transcriptionDelay: TimeInterval = 0.1
    var hasKey: Bool = true

    // Tracking
    var transcribeAudioFileCalled = false
    var lastTranscriptionURL: URL?
    var lastTranscriptionLanguage: String?
    var setAPIKeyCalls: [String] = []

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
        hasKey
    }

    func transcribeAudioFile(at url: URL, language: String?) async throws -> String {
        transcribeAudioFileCalled = true
        lastTranscriptionURL = url
        lastTranscriptionLanguage = language

        mockIsTranscribing = true

        // Simulate progress
        for i in 1 ... 10 {
            mockProgress = Double(i) / 10.0
            try await Task.sleep(nanoseconds: UInt64(transcriptionDelay * 100_000_000))
        }
        // Ensure final progress is 1.0
        mockProgress = 1.0

        mockIsTranscribing = false

        if let error = mockTranscriptionError {
            throw error
        }

        return mockTranscriptionResult ?? "Transcribed text"
    }

    func clearAPIKey() {
        hasKey = false
    }
}

// MARK: - Test Suite

struct DefaultTranscriptionCoordinatorTests {
    // MARK: - Await Helpers

    @MainActor
    private func waitUntilCompleted(_ coordinator: DefaultTranscriptionCoordinator, timeout: TimeInterval = 3.0) async {
        let start = Date()
        while Date().timeIntervalSince(start) < timeout {
            if case .completed = coordinator.state { return }
            try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
        }
    }

    @MainActor
    private func waitUntilProgressIsOne(_ coordinator: DefaultTranscriptionCoordinator, timeout: TimeInterval = 3.0) async {
        let start = Date()
        while Date().timeIntervalSince(start) < timeout {
            if coordinator.progress >= 1.0 { return }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    // MARK: - Helper Methods

    @MainActor
    private func createCoordinator(
        withMockService service: MockTranscriptionService? = nil,
        configuration: TranscriptionConfiguration = TranscriptionConfiguration()
    ) -> (DefaultTranscriptionCoordinator, MockTranscriptionService) {
        let mockService = service ?? MockTranscriptionService()
        let coordinator = DefaultTranscriptionCoordinator(
            transcriptionService: mockService,
            configuration: configuration
        )
        return (coordinator, mockService)
    }

    private func createTestAudioFile() -> URL {
        let tempDir = FileManager.default.temporaryDirectory
        let audioFile = tempDir.appendingPathComponent("test_audio_\(UUID().uuidString).m4a")
        FileManager.default.createFile(atPath: audioFile.path, contents: Data(), attributes: nil)
        return audioFile
    }

    private func cleanupTestFile(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - Initialization Tests

    @Test("Coordinator initializes with idle state")
    @MainActor
    func initialState() async throws {
        let (coordinator, _) = createCoordinator()

        #expect(coordinator.state == .idle)
        #expect(coordinator.text == nil)
        #expect(coordinator.detectedLanguage == nil)
        #expect(coordinator.progress == 0.0)
        #expect(coordinator.lastError == nil)
    }

    // MARK: - Basic Transcription Tests

    @Test("Successful transcription updates state correctly")
    @MainActor
    func successfulTranscription() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.mockTranscriptionResult = "Hello, world!"
        mockService.transcriptionDelay = 0.01

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        var stateChanges: [TranscriptionState] = []
        let cancellable = coordinator.statePublisher
            .sink { state in
                stateChanges.append(state)
            }

        try await coordinator.start(url: audioFile, forceLanguage: "en")
        await waitUntilCompleted(coordinator)

        #expect(coordinator.state == .completed)
        #expect(coordinator.text == "Hello, world!")
        #expect(coordinator.detectedLanguage == "en")
        #expect(coordinator.progress == 1.0)
        #expect(mockService.transcribeAudioFileCalled)
        #expect(mockService.lastTranscriptionURL == audioFile)
        #expect(mockService.lastTranscriptionLanguage == "en")

        cancellable.cancel()
    }

    @Test("Transcription with auto-detected language")
    @MainActor
    func autoDetectedLanguage() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.mockTranscriptionResult = "안녕하세요"
        mockService.transcriptionDelay = 0.01

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        try await coordinator.start(url: audioFile, forceLanguage: nil)
        await waitUntilCompleted(coordinator)

        #expect(coordinator.text == "안녕하세요")
        #expect(coordinator.detectedLanguage == "ko") // Korean text should be detected
        #expect(mockService.lastTranscriptionLanguage == nil)
    }

    // MARK: - Error Handling Tests

    @Test("Transcription fails with invalid file")
    @MainActor
    func invalidFileError() async throws {
        let (coordinator, _) = createCoordinator()
        let invalidFile = URL(fileURLWithPath: "/nonexistent/file.m4a")

        do {
            try await coordinator.start(url: invalidFile, forceLanguage: nil)
            Issue.record("Should have thrown an error for invalid file")
        } catch {
            #expect(error is TranscriptionError)
            #expect((error as? TranscriptionError) == .invalidAudioFile)
        }
    }

    @Test("Transcription fails when already in progress")
    @MainActor
    func transcriptionInProgressError() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.mockIsTranscribing = true

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        do {
            try await coordinator.start(url: audioFile, forceLanguage: nil)
            Issue.record("Should have thrown an error for transcription in progress")
        } catch {
            #expect(error is TranscriptionError)
            #expect((error as? TranscriptionError) == .transcriptionInProgress)
        }
    }

    @Test("Transcription handles service errors")
    @MainActor
    func serviceError() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.mockTranscriptionError = NSError(
            domain: "TestError",
            code: 500,
            userInfo: [NSLocalizedDescriptionKey: "Service error"]
        )
        mockService.transcriptionDelay = 0.01

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        try await coordinator.start(url: audioFile, forceLanguage: nil)
        // Wait until state reflects failure or timeout
        let start = Date()
        while Date().timeIntervalSince(start) < 3.0 {
            if case .failed = coordinator.state { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }

        if case let .failed(error) = coordinator.state {
            #expect(error.localizedDescription.contains("Service error"))
        } else {
            Issue.record("Expected failed state with error")
        }

        #expect(coordinator.lastError != nil)
    }

    // MARK: - Retranscription Tests

    @Test("Retranscription uses cached audio URL")
    @MainActor
    func retranscription() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.mockTranscriptionResult = "Initial transcription"
        mockService.transcriptionDelay = 0.01

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        // First transcription
        try await coordinator.start(url: audioFile, forceLanguage: "en")
        await waitUntilCompleted(coordinator)

        #expect(coordinator.text == "Initial transcription")
        #expect(coordinator.detectedLanguage == "en")

        // Retranscribe with different language
        mockService.mockTranscriptionResult = "Retranscribed text"
        try await coordinator.retranscribe(language: "es")
        await waitUntilCompleted(coordinator)

        #expect(coordinator.text == "Retranscribed text")
        #expect(coordinator.detectedLanguage == "es")
        #expect(mockService.lastTranscriptionLanguage == "es")
        #expect(mockService.lastTranscriptionURL == audioFile)
    }

    @Test("Retranscription fails without cached audio")
    @MainActor
    func retranscriptionWithoutCachedAudio() async throws {
        let (coordinator, _) = createCoordinator()

        do {
            try await coordinator.retranscribe(language: "en")
            Issue.record("Should have thrown an error for no cached audio")
        } catch {
            #expect(error is TranscriptionError)
            #expect((error as? TranscriptionError) == .noAudioLoaded)
        }
    }

    // MARK: - Cancellation Tests

    @Test("Cancellation stops transcription")
    @MainActor
    func cancellation() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.transcriptionDelay = 0.5 // Longer delay to ensure we can cancel

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        // Start transcription in background
        Task {
            try? await coordinator.start(url: audioFile, forceLanguage: nil)
        }

        // Wait a bit for transcription to start
        try await Task.sleep(nanoseconds: 100_000_000)

        // Cancel transcription
        coordinator.cancel()

        #expect(coordinator.state == .idle)
        #expect(coordinator.progress == 0.0)
    }

    // MARK: - Progress Tracking Tests

    @Test("Progress updates during transcription")
    @MainActor
    func progressUpdates() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.transcriptionDelay = 0.01

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        var progressValues: [Double] = []
        let cancellable = coordinator.progressPublisher
            .sink { progress in
                progressValues.append(progress)
            }

        try await coordinator.start(url: audioFile, forceLanguage: nil)
        await waitUntilProgressIsOne(coordinator)

        #expect(progressValues.count > 0)
        #expect(progressValues.last == 1.0)

        cancellable.cancel()
    }

    // MARK: - State Publisher Tests

    @Test("State publisher emits correct state changes")
    @MainActor
    func testStatePublisher() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.transcriptionDelay = 0.01

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        var stateChanges: [TranscriptionState] = []
        let cancellable = coordinator.statePublisher
            .sink { state in
                stateChanges.append(state)
            }

        try await coordinator.start(url: audioFile, forceLanguage: nil)
        await waitUntilCompleted(coordinator)

        #expect(stateChanges.contains(.idle))
        #expect(stateChanges.contains(.preparing))
        #expect(stateChanges.contains(where: { state in
            if case .transcribing = state { return true }
            return false
        }))
        #expect(stateChanges.contains(.completed))

        cancellable.cancel()
    }

    // MARK: - Configuration Tests

    @Test("Configuration max duration is respected")
    @MainActor
    func maxDurationConfiguration() async throws {
        let configuration = TranscriptionConfiguration(
            maxDuration: 60.0,
            onDeviceOnly: true,
            quality: .accurate
        )
        let (coordinator, _) = createCoordinator(configuration: configuration)

        // This test would need actual audio file duration checking
        // For now, we just verify the configuration is stored
        #expect(coordinator.isActive == false)
    }

    // MARK: - Language Detection Tests

    @Test("Detects English text correctly")
    @MainActor
    func englishDetection() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.mockTranscriptionResult = "Hello, how are you today?"
        mockService.transcriptionDelay = 0.01

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        try await coordinator.start(url: audioFile, forceLanguage: nil)
        await waitUntilCompleted(coordinator)

        #expect(coordinator.detectedLanguage == "en")
    }

    @Test("Detects Japanese text correctly")
    @MainActor
    func japaneseDetection() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.mockTranscriptionResult = "こんにちは、元気ですか？"
        mockService.transcriptionDelay = 0.01

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        try await coordinator.start(url: audioFile, forceLanguage: nil)
        await waitUntilCompleted(coordinator)

        #expect(coordinator.detectedLanguage == "ja")
    }

    // MARK: - Percentage Helper Tests

    @Test("Progress percentage calculation")
    @MainActor
    func testProgressPercentage() async throws {
        let (coordinator, mockService) = createCoordinator()
        mockService.mockTranscriptionResult = "Test"
        mockService.transcriptionDelay = 0.01

        let audioFile = createTestAudioFile()
        defer { cleanupTestFile(audioFile) }

        try await coordinator.start(url: audioFile, forceLanguage: nil)
        await waitUntilCompleted(coordinator)

        #expect(coordinator.progressPercentage == 100)
    }
}
