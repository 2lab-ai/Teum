import Foundation

// MARK: - Platform services

// Capabilities the core asks for; each platform package (TeumApple on Apple devices) implements them.

// MARK: - Sync Protocol

public protocol IGitHubSyncManager {
    func push(notes: [DayNote]) throws
    func retryQueuedSyncs()
    func pull() -> [DayNote]
}

// MARK: - Audio Metadata Protocol

public protocol IAudioMetadataService {
    func saveRecording(_ recording: AudioRecording)
    func loadRecordings(ids: [UUID]) -> [AudioRecording]
    @discardableResult func deleteRecording(_ id: UUID) -> Bool
    func loadAllRecordings() -> [AudioRecording]
    var audioRecordingsDirectory: URL? { get }
}
