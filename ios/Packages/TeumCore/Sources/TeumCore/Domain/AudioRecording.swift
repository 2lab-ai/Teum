import Foundation

public struct AudioRecording: Identifiable, Codable {
    public let id: UUID
    public var noteId: UUID
    public var fileName: String
    public var duration: TimeInterval
    public var fileSize: Int64
    public var createdAt: Date
    public var transcription: String?
    public var transcriptionLanguage: String?
    public var sha256Hash: String? // SHA256 hash of the original audio file for integrity verification

    public init(
        id: UUID = UUID(),
        noteId: UUID,
        fileName: String,
        duration: TimeInterval = 0,
        fileSize: Int64 = 0,
        createdAt: Date = Date(),
        transcription: String? = nil,
        transcriptionLanguage: String? = nil,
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

    public var formattedDuration: String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    public var formattedFileSize: String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: fileSize)
    }
}
