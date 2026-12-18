//
//  TranscriptionCoordinator.swift
//  Application
//
//  Coordinator protocol for managing transcription operations
//  Following Clean Architecture principles - Application layer orchestration
//

import Combine
import Foundation

// MARK: - Transcription State

/// Represents the current state of a transcription operation
public enum TranscriptionState: Equatable {
    /// No transcription is currently active
    case idle

    /// Preparing for transcription (loading model, preprocessing audio)
    case preparing

    /// Actively transcribing with progress indication (0.0 to 1.0)
    case transcribing(progress: Double)

    /// Transcription completed successfully
    case completed

    /// Transcription failed with an error
    case failed(Error)

    // Custom equality for Error cases
    public static func == (lhs: TranscriptionState, rhs: TranscriptionState) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle),
             (.preparing, .preparing),
             (.completed, .completed):
            true
        case let (.transcribing(lProgress), .transcribing(rProgress)):
            lProgress == rProgress
        case let (.failed(lError), .failed(rError)):
            // Compare error descriptions for equality
            (lError as NSError).domain == (rError as NSError).domain &&
                (lError as NSError).code == (rError as NSError).code
        default:
            false
        }
    }
}

// MARK: - Transcription Coordinator Protocol

/// Coordinates transcription operations with state management
/// This protocol defines the interface for transcription orchestration in the Application layer
@MainActor
public protocol TranscriptionCoordinator: AnyObject {
    // MARK: - Published Properties

    /// Current transcription state
    var state: TranscriptionState { get }

    /// Publisher for state changes
    var statePublisher: AnyPublisher<TranscriptionState, Never> { get }

    /// Transcribed text result
    var text: String? { get }

    /// Publisher for text changes
    var textPublisher: AnyPublisher<String?, Never> { get }

    /// Detected language code (e.g., "en", "ko", "ja")
    var detectedLanguage: String? { get }

    /// Publisher for detected language changes
    var detectedLanguagePublisher: AnyPublisher<String?, Never> { get }

    /// Current transcription progress (0.0 to 1.0)
    var progress: Double { get }

    /// Publisher for progress updates
    var progressPublisher: AnyPublisher<Double, Never> { get }

    /// Last error encountered during transcription
    var lastError: Error? { get }

    /// Publisher for error updates
    var lastErrorPublisher: AnyPublisher<Error?, Never> { get }

    // MARK: - Methods

    /// Start transcription of audio at the given URL
    /// - Parameters:
    ///   - url: URL of the audio file to transcribe
    ///   - forceLanguage: Optional language code to force specific language detection (nil for auto-detect)
    /// - Throws: Error if transcription cannot be started
    func start(url: URL, forceLanguage: String?) async throws

    /// Retranscribe the current audio with a different language
    /// - Parameter language: Language code to use for transcription
    /// - Throws: Error if retranscription cannot be started or no audio is loaded
    func retranscribe(language: String) async throws

    /// Cancel the current transcription operation
    func cancel()
}

// MARK: - Transcription Error

/// Errors specific to transcription operations
public enum TranscriptionError: LocalizedError, Equatable {
    case noAudioLoaded
    case invalidAudioFile
    case transcriptionInProgress
    case languageNotSupported(String)
    case modelNotAvailable
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .noAudioLoaded:
            "No audio file loaded for transcription"
        case .invalidAudioFile:
            "Invalid audio file format"
        case .transcriptionInProgress:
            "Another transcription is already in progress"
        case let .languageNotSupported(language):
            "Language '\(language)' is not supported for transcription"
        case .modelNotAvailable:
            "Transcription model is not available"
        case .cancelled:
            "Transcription was cancelled"
        }
    }
}

// MARK: - Transcription Configuration

/// Configuration options for transcription
public struct TranscriptionConfiguration {
    /// Maximum duration of audio to transcribe (in seconds)
    public let maxDuration: TimeInterval

    /// Whether to use on-device processing only
    public let onDeviceOnly: Bool

    /// Preferred quality level (affects speed vs accuracy)
    public let quality: TranscriptionQuality

    /// Whether to include timestamps in the transcription
    public let includeTimestamps: Bool

    /// Whether to detect multiple speakers
    public let detectSpeakers: Bool

    public init(
        maxDuration: TimeInterval = 3600, // 1 hour default
        onDeviceOnly: Bool = true,
        quality: TranscriptionQuality = .balanced,
        includeTimestamps: Bool = false,
        detectSpeakers: Bool = false
    ) {
        self.maxDuration = maxDuration
        self.onDeviceOnly = onDeviceOnly
        self.quality = quality
        self.includeTimestamps = includeTimestamps
        self.detectSpeakers = detectSpeakers
    }
}

/// Quality levels for transcription
public enum TranscriptionQuality {
    /// Fastest processing, lower accuracy
    case fast

    /// Balanced speed and accuracy
    case balanced

    /// Highest accuracy, slower processing
    case accurate
}

// MARK: - Transcription Output

/// Detailed output from a transcription operation
public struct TranscriptionOutput {
    /// The transcribed text
    public let text: String

    /// Detected or specified language
    public let language: String

    /// Confidence score (0.0 to 1.0)
    public let confidence: Double

    /// Duration of the audio in seconds
    public let audioDuration: TimeInterval

    /// Time taken to transcribe in seconds
    public let processingTime: TimeInterval

    /// Timestamps if requested (array of (start, end, text) tuples)
    public let timestamps: [(start: TimeInterval, end: TimeInterval, text: String)]?

    /// Speaker segments if speaker detection was enabled
    public let speakers: [SpeakerSegment]?

    public init(
        text: String,
        language: String,
        confidence: Double,
        audioDuration: TimeInterval,
        processingTime: TimeInterval,
        timestamps: [(start: TimeInterval, end: TimeInterval, text: String)]? = nil,
        speakers: [SpeakerSegment]? = nil
    ) {
        self.text = text
        self.language = language
        self.confidence = confidence
        self.audioDuration = audioDuration
        self.processingTime = processingTime
        self.timestamps = timestamps
        self.speakers = speakers
    }
}

/// Represents a segment of audio attributed to a specific speaker
public struct SpeakerSegment {
    /// Speaker identifier (e.g., "Speaker 1", "Speaker 2")
    public let speakerId: String

    /// Start time of the segment
    public let startTime: TimeInterval

    /// End time of the segment
    public let endTime: TimeInterval

    /// Text spoken in this segment
    public let text: String

    public init(
        speakerId: String,
        startTime: TimeInterval,
        endTime: TimeInterval,
        text: String
    ) {
        self.speakerId = speakerId
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
    }
}
