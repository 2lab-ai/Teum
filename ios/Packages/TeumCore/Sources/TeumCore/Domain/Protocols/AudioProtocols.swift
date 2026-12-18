import Foundation

// MARK: - Audio Recording

/// Audio recording metadata returned by the audio service
public struct AudioRecordingMetadata: Codable, Identifiable {
    public let id: UUID
    public let fileName: String
    public let duration: TimeInterval
    public let fileSize: Int64
    public let createdAt: Date
    public let fileURL: URL
    public var transcription: String?
    public var noteId: UUID?

    public init(
        id: UUID = UUID(),
        fileName: String,
        duration: TimeInterval,
        fileSize: Int64,
        createdAt: Date = Date(),
        fileURL: URL,
        transcription: String? = nil,
        noteId: UUID? = nil
    ) {
        self.id = id
        self.fileName = fileName
        self.duration = duration
        self.fileSize = fileSize
        self.createdAt = createdAt
        self.fileURL = fileURL
        self.transcription = transcription
        self.noteId = noteId
    }
}

/// Protocol for audio recording service
/// TeumApple implements it on Apple devices
public protocol IAudioRecordingService {
    func checkPermission() async -> Bool
    func startRecording() async throws
    func stopRecording() async throws -> AudioRecordingMetadata
    var isRecording: Bool { get }
}

// MARK: - Speech Recognition

/// Protocol for speech recognition service
/// TeumApple implements it on Apple devices
public protocol ISpeechRecognitionService {
    func transcribeAudioFile(at url: URL) async throws -> String
}
