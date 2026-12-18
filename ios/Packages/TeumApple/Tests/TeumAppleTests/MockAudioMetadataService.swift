@testable import TeumApple
import TeumCore
import Foundation

// MARK: - Mock Audio Metadata Service

class MockAudioMetadataService: IAudioMetadataService {
    private var recordings: [UUID: AudioRecording] = [:]

    var audioRecordingsDirectory: URL? {
        StorageLocation.documents()
            .appendingPathComponent("AudioRecordings")
    }

    func addRecording(_ recording: AudioRecording) {
        recordings[recording.id] = recording
    }

    func loadRecordings(ids: [UUID]) -> [AudioRecording] {
        ids.compactMap { recordings[$0] }
    }

    func loadRecording(id: UUID) -> AudioRecording? {
        recordings[id]
    }

    func saveRecording(_ recording: AudioRecording) {
        recordings[recording.id] = recording
    }

    @discardableResult
    func deleteRecording(_ id: UUID) -> Bool {
        let exists = recordings[id] != nil
        recordings.removeValue(forKey: id)
        return exists
    }

    func loadAllRecordings() -> [AudioRecording] {
        Array(recordings.values)
    }
}
