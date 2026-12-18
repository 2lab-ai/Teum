import Combine
import TeumCore
import Foundation

#if os(iOS) && !EXTENSION

    /// Adapter that wraps WhisperTranscriptionService to conform to ITranscriptionService
    /// NO fallback to SpeechRecognitionService - throws error if API key is missing
    public final class WhisperTranscriptionServiceAdapter: ITranscriptionService {
        // MARK: - Properties

        private let whisperService = WhisperTranscriptionService.shared
        private var cancellables = Set<AnyCancellable>()

        // MARK: - ITranscriptionService Protocol

        public var isTranscribing: Bool {
            // Since whisperService is MainActor-isolated, we need to access it asynchronously
            // For now, return false as a default since we can't access MainActor synchronously
            // The actual transcription state will be managed by the coordinator
            false
        }

        public var transcriptionProgress: Double {
            // Since whisperService is MainActor-isolated, we need to access it asynchronously
            // For now, return 0.0 as a default since we can't access MainActor synchronously
            // The actual progress will be managed by the coordinator
            0.0
        }

        // MARK: - Initialization

        public init() {
            // No initialization needed - uses singleton WhisperTranscriptionService
        }

        // MARK: - API Key Management

        @MainActor
        public func setAPIKey(_ key: String) {
            whisperService.setAPIKey(key)
        }

        public func hasAPIKey() -> Bool {
            // Check UserDefaults directly to avoid MainActor issues
            let userDefaults = UserDefaults.standard
            if let apiKey = userDefaults.string(forKey: "whisperAPIKey"), !apiKey.isEmpty {
                return true
            }
            return false
        }

        @MainActor
        public func clearAPIKey() {
            // Clear the API key by setting it to nil
            whisperService.setAPIKey("")
        }

        // MARK: - Transcription

        @MainActor
        public func transcribeAudioFile(at url: URL, language: String?) async throws -> String {
            // Check for API key first - NO fallback
            guard hasAPIKey() else {
                throw TranscriptionAdapterError.missingAPIKey
            }

            // Validate file exists
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw TranscriptionAdapterError.fileNotFound(url)
            }

            do {
                // Call whisperService directly since we're on MainActor
                let result = try await whisperService.transcribeAudioFile(at: url, language: language)
                return result
            } catch {
                // Wrap errors for better context
                throw TranscriptionAdapterError.transcriptionFailed(error)
            }
        }
    }

    // MARK: - Error Types

    public enum TranscriptionAdapterError: LocalizedError {
        case missingAPIKey
        case fileNotFound(URL)
        case transcriptionFailed(Error)

        public var errorDescription: String? {
            switch self {
            case .missingAPIKey:
                "Whisper API key is required for transcription. Please configure your API key in Settings."
            case let .fileNotFound(url):
                "Audio file not found at: \(url.lastPathComponent)"
            case let .transcriptionFailed(error):
                "Transcription failed: \(error.localizedDescription)"
            }
        }

        public var recoverySuggestion: String? {
            switch self {
            case .missingAPIKey:
                "Go to Settings > Transcription and enter your OpenAI API key."
            case .fileNotFound:
                "Ensure the audio file exists and try again."
            case .transcriptionFailed:
                "Check your internet connection and API key validity."
            }
        }
    }

#endif // os(iOS) && !EXTENSION
