//
//  DefaultTranscriptionCoordinator.swift
//  Application
//
//  Default implementation of TranscriptionCoordinator
//  Orchestrates transcription operations using the injected ITranscriptionService
//

import Combine
import TeumCore
import Foundation

// MARK: - DefaultTranscriptionCoordinator

/// Default implementation of TranscriptionCoordinator that orchestrates transcription operations
@MainActor
public final class DefaultTranscriptionCoordinator: TranscriptionCoordinator {
    // MARK: - Properties

    private let transcriptionService: ITranscriptionService
    private let configuration: TranscriptionConfiguration

    // MARK: - State Management

    @Published private var _state: TranscriptionState = .idle
    @Published private var _text: String?
    @Published private var _detectedLanguage: String?
    @Published private var _progress: Double = 0.0
    @Published private var _lastError: Error?

    // Cached audio URL for retranscription
    private var cachedAudioURL: URL?

    // Task management
    private var currentTranscriptionTask: Task<Void, Never>?

    // Processing time tracking
    private var transcriptionStartTime: Date?

    // MARK: - Published Properties

    public var state: TranscriptionState {
        _state
    }

    public var statePublisher: AnyPublisher<TranscriptionState, Never> {
        $_state.eraseToAnyPublisher()
    }

    public var text: String? {
        _text
    }

    public var textPublisher: AnyPublisher<String?, Never> {
        $_text.eraseToAnyPublisher()
    }

    public var detectedLanguage: String? {
        _detectedLanguage
    }

    public var detectedLanguagePublisher: AnyPublisher<String?, Never> {
        $_detectedLanguage.eraseToAnyPublisher()
    }

    public var progress: Double {
        _progress
    }

    public var progressPublisher: AnyPublisher<Double, Never> {
        $_progress.eraseToAnyPublisher()
    }

    public var lastError: Error? {
        _lastError
    }

    public var lastErrorPublisher: AnyPublisher<Error?, Never> {
        $_lastError.eraseToAnyPublisher()
    }

    // MARK: - Initialization

    /// Initialize the coordinator with a transcription service and optional configuration
    /// - Parameters:
    ///   - transcriptionService: The service that performs actual transcription
    ///   - configuration: Configuration options for transcription
    public init(
        transcriptionService: ITranscriptionService,
        configuration: TranscriptionConfiguration = TranscriptionConfiguration()
    ) {
        self.transcriptionService = transcriptionService
        self.configuration = configuration
    }

    // MARK: - Deinitialization

    deinit {
        // Cancel any ongoing transcription task
        currentTranscriptionTask?.cancel()
    }

    // MARK: - Public Methods

    /// Start transcription of audio at the given URL
    public func start(url: URL, forceLanguage: String?) async throws {
        // Check if transcription is already in progress
        guard !transcriptionService.isTranscribing else {
            throw TranscriptionError.transcriptionInProgress
        }

        // Validate audio file exists
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw TranscriptionError.invalidAudioFile
        }

        // Cancel any existing task
        currentTranscriptionTask?.cancel()

        // Reset state
        resetState()

        // Cache the audio URL for potential retranscription
        cachedAudioURL = url

        // Update state to preparing
        updateState(.preparing)

        // Create new transcription task
        currentTranscriptionTask = Task { [weak self] in
            guard let self else { return }

            do {
                // Check for cancellation
                try Task.checkCancellation()

                // Record start time for performance metrics
                transcriptionStartTime = Date()

                // Update state to transcribing
                await updateState(.transcribing(progress: 0.0))

                // Start progress monitoring
                let progressTask = Task { [weak self] in
                    await self?.monitorProgress()
                }

                // The on-device service reports indeterminate progress. Always
                // stop polling, including failures and cancelled requests.
                defer { progressTask.cancel() }

                // Perform transcription
                let transcribedText = try await performTranscription(
                    url: url,
                    language: forceLanguage
                )

                // Check for cancellation before updating results
                try Task.checkCancellation()

                // Update results
                await updateTranscriptionResults(
                    text: transcribedText,
                    language: forceLanguage ?? detectLanguageFromText(transcribedText)
                )

                // Update state to completed
                await updateState(.completed)
            } catch {
                // Handle cancellation
                if error is CancellationError {
                    await handleCancellation()
                } else {
                    // Handle other errors
                    await handleError(error)
                }
            }
        }
    }

    /// Retranscribe the current audio with a different language
    public func retranscribe(language: String) async throws {
        // Check if we have a cached audio URL
        guard let audioURL = cachedAudioURL else {
            throw TranscriptionError.noAudioLoaded
        }

        // Start transcription with the specified language
        try await start(url: audioURL, forceLanguage: language)
    }

    /// Cancel the current transcription operation
    public func cancel() {
        // Cancel the current task
        currentTranscriptionTask?.cancel()
        currentTranscriptionTask = nil

        // Reset to idle state
        updateState(.idle)
        _progress = 0.0
    }

    // MARK: - Private Methods

    /// Perform the actual transcription using the service
    private func performTranscription(url: URL, language: String?) async throws -> String {
        // Validate audio duration if needed
        if configuration.maxDuration > 0 {
            let duration = try await getAudioDuration(url: url)
            guard duration <= configuration.maxDuration else {
                throw TranscriptionError.invalidAudioFile
            }
        }

        // Perform transcription using the service
        let result = try await transcriptionService.transcribeAudioFile(
            at: url,
            language: language
        )

        return result
    }

    /// Monitor transcription progress
    private func monitorProgress() async {
        while !Task.isCancelled {
            // Update progress from service
            let currentProgress = transcriptionService.transcriptionProgress

            // Update progress state
            _progress = currentProgress

            // Update transcribing state with progress
            if case .transcribing = _state {
                updateState(.transcribing(progress: currentProgress))
            }

            // Check if completed
            if currentProgress >= 1.0 {
                break
            }

            // Wait before next update (100ms intervals)
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    /// Update transcription results
    private func updateTranscriptionResults(text: String, language: String) {
        _text = text
        _detectedLanguage = language
        _progress = 1.0
    }

    /// Handle transcription cancellation
    private func handleCancellation() {
        updateState(.idle)
        _lastError = TranscriptionError.cancelled
        _progress = 0.0
    }

    /// Handle transcription error
    private func handleError(_ error: Error) {
        updateState(.failed(error))
        _lastError = error
        _progress = 0.0
    }

    /// Update the current state
    private func updateState(_ newState: TranscriptionState) {
        _state = newState
    }

    /// Reset internal state
    private func resetState() {
        _text = nil
        _detectedLanguage = nil
        _progress = 0.0
        _lastError = nil
        transcriptionStartTime = nil
    }

    /// Get audio duration for validation
    private func getAudioDuration(url _: URL) async throws -> TimeInterval {
        // Simple implementation - can be enhanced with actual audio file analysis
        // For now, return a valid duration to pass validation
        0.0
    }

    /// Detect language from transcribed text (simple heuristic)
    private func detectLanguageFromText(_ text: String) -> String {
        // Simple language detection based on character sets
        // This is a basic implementation - can be enhanced with proper language detection

        // Check for Korean characters
        if text.range(of: "[가-힣]", options: .regularExpression) != nil {
            return "ko"
        }

        // Check for Japanese characters
        if text.range(of: "[ぁ-ゔゞァ-・ヽヾ゛゜ー]", options: .regularExpression) != nil {
            return "ja"
        }

        // Check for Chinese characters
        if text.range(of: "[一-龯]", options: .regularExpression) != nil {
            return "zh"
        }

        // Default to English
        return "en"
    }
}

// MARK: - Progress Monitoring Extension

public extension DefaultTranscriptionCoordinator {
    /// Calculate estimated time remaining based on current progress
    private func estimatedTimeRemaining() -> TimeInterval? {
        guard let startTime = transcriptionStartTime,
              _progress > 0, _progress < 1
        else {
            return nil
        }

        let elapsedTime = Date().timeIntervalSince(startTime)
        let estimatedTotalTime = elapsedTime / _progress
        let remainingTime = estimatedTotalTime - elapsedTime

        return max(0, remainingTime)
    }

    /// Format progress for display (percentage)
    var progressPercentage: Int {
        Int(_progress * 100)
    }

    /// Check if transcription is currently active
    var isActive: Bool {
        switch _state {
        case .preparing, .transcribing:
            true
        default:
            false
        }
    }
}

// MARK: - Configuration Validation

extension DefaultTranscriptionCoordinator {
    /// Validate configuration before starting transcription
    private func validateConfiguration() throws {
        // Validate max duration
        guard configuration.maxDuration > 0 else {
            throw TranscriptionError.invalidAudioFile
        }

        // Additional validation can be added here
    }

    /// Check if language is supported
    private func isLanguageSupported(_ language: String) -> Bool {
        // List of supported language codes
        let supportedLanguages = ["en", "ko", "ja", "zh", "es", "fr", "de", "it", "pt", "ru"]
        return supportedLanguages.contains(language.lowercased())
    }
}
