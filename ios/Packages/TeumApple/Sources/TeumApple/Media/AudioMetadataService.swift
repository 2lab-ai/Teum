import TeumCore
import Foundation

/// Service for managing audio recording metadata and file storage
/// This handles the persistence and association of audio recordings with notes
public class AudioMetadataService: IAudioMetadataService {
    private let userDefaults: UserDefaults
    private let fileManager: FileManager
    private let audioRecordingsKey = "audioRecordings"

    public init(
        userDefaults: UserDefaults = (UserDefaults.appGroup ?? .standard),
        fileManager: FileManager = .default
    ) {
        self.userDefaults = userDefaults
        self.fileManager = fileManager
    }

    // MARK: - Directory Management

    /// Get the audio recordings directory URL
    public var audioRecordingsDirectory: URL? {
        StorageLocation.recordings(using: fileManager)
    }

    // MARK: - Metadata Storage

    /// Save audio recording metadata
    public func saveRecording(_ recording: AudioRecording) {
        // Validate and sanitize incoming recording
        let validation = SchemaValidation.audioRecording(recording)
        if !validation.errors.isEmpty { MonoLogger.general.warning(validation.errors.joined(separator: "; ")) }
        guard let validRecording = validation.value else { return }

        var recordings = loadAllRecordings()
        if let recordingIndex = recordings.firstIndex(where: { $0.id == validRecording.id }) {
            recordings[recordingIndex] = validRecording
        } else {
            recordings.append(validRecording)
        }

        if let data = try? JSONEncoder().encode(recordings) {
            userDefaults.set(data, forKey: audioRecordingsKey)
        }
    }

    /// Load all audio recordings metadata
    public func loadAllRecordings() -> [AudioRecording] {
        guard let data = userDefaults.data(forKey: audioRecordingsKey),
              let recordings = try? JSONDecoder().decode([AudioRecording].self, from: data)
        else {
            return []
        }
        // Validate loaded data and heal if needed
        let validated = recordings.validated { SchemaValidation.audioRecording($0) }
        if !validated.errors.isEmpty { MonoLogger.general.warning(validated.errors.joined(separator: "; ")) }
        if validated.items.count != recordings.count {
            if let healed = try? JSONEncoder().encode(validated.items) {
                userDefaults.set(healed, forKey: audioRecordingsKey)
            }
        }
        return validated.items
    }

    /// Get audio recordings by IDs
    public func loadRecordings(ids: [UUID]) -> [AudioRecording] {
        let allRecordings = loadAllRecordings()
        return ids.compactMap { id in
            allRecordings.first { $0.id == id }
        }
    }

    /// Delete recording metadata and file
    public func deleteRecording(_ recordingId: UUID) -> Bool {
        var recordings = loadAllRecordings()
        guard let recordingIdx = recordings.firstIndex(where: { $0.id == recordingId }) else {
            return false
        }

        let recording = recordings[recordingIdx]

        // Delete actual audio file
        if let audioDir = audioRecordingsDirectory {
            let fileURL = audioDir.appendingPathComponent(recording.fileName)
            try? fileManager.removeItem(at: fileURL)
        }

        // Remove from metadata storage
        recordings.remove(at: recordingIdx)
        if let data = try? JSONEncoder().encode(recordings) {
            userDefaults.set(data, forKey: audioRecordingsKey)
        }

        return true
    }

    /// Delete multiple recordings
    public func deleteRecordings(_ recordingIds: [UUID]) {
        for id in recordingIds {
            _ = deleteRecording(id)
        }
    }

    // MARK: - File Management

    /// Get file URL for a recording
    public func fileURL(for recording: AudioRecording) -> URL? {
        guard let audioDir = audioRecordingsDirectory else { return nil }
        return audioDir.appendingPathComponent(recording.fileName)
    }

    /// Check if recording file exists
    public func fileExists(for recording: AudioRecording) -> Bool {
        guard let url = fileURL(for: recording) else { return false }
        return fileManager.fileExists(atPath: url.path)
    }

    /// Get file size for a recording
    public func fileSize(for recording: AudioRecording) -> Int64? {
        guard let url = fileURL(for: recording),
              let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? Int64
        else {
            return nil
        }
        return size
    }
}
