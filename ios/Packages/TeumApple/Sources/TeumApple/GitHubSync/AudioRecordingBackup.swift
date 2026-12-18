import Foundation

/// Audio metadata stored at `audio/YYYY/MM/<noteUUID>/<recUUID>.json`.
public struct AudioRecordingBackup: Codable {
    public let id: String
    public let noteId: String
    public let fileName: String
    public let duration: TimeInterval
    public let fileSize: Int64
    public let createdAt: Date
    public let transcription: String // Required field - must always have transcription
    public let transcriptionLanguage: String?
    public let sha256Hash: String? // SHA256 hash of original audio file for integrity verification

    public init(
        id: String,
        noteId: String,
        fileName: String,
        duration: TimeInterval,
        fileSize: Int64,
        createdAt: Date,
        transcription: String, // Required parameter
        transcriptionLanguage: String?,
        sha256Hash: String? = nil
    ) {
        self.id = id
        self.noteId = noteId
        self.fileName = fileName
        self.duration = duration
        self.fileSize = fileSize
        self.createdAt = createdAt
        self.transcription = transcription
        self.transcriptionLanguage = transcriptionLanguage
        self.sha256Hash = sha256Hash
    }
}
