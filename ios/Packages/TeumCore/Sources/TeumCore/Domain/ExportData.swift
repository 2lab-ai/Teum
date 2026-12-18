import Foundation

// MARK: - Export Error

public enum ExportError: LocalizedError {
    case invalidFormat
    case encodingFailed
    case archiveCreationFailed
    case fileSystemError(Error)

    public var errorDescription: String? {
        switch self {
        case .invalidFormat: "Invalid export format"
        case .encodingFailed: "Failed to encode data for export"
        case .archiveCreationFailed: "Failed to create archive for export"
        case let .fileSystemError(error):
            "File system error: \(error.localizedDescription)"
        }
    }
}

// MARK: - Export Statistics

public struct ExportStatistics: Codable {
    public let totalNotes: Int
    public let totalCharacters: Int
    public let averageLength: Int
    public let longestStreak: Int
    public let mostProductiveWeekday: String
    public let firstNoteDate: Date?
    public let lastNoteDate: Date?

    public init(
        totalNotes: Int,
        totalCharacters: Int,
        averageLength: Int,
        longestStreak: Int,
        mostProductiveWeekday: String,
        firstNoteDate: Date?,
        lastNoteDate: Date?
    ) {
        self.totalNotes = totalNotes
        self.totalCharacters = totalCharacters
        self.averageLength = averageLength
        self.longestStreak = longestStreak
        self.mostProductiveWeekday = mostProductiveWeekday
        self.firstNoteDate = firstNoteDate
        self.lastNoteDate = lastNoteDate
    }
}

// MARK: - Enhanced Export Types

/// Enhanced export data with full metadata and versioning
public struct EnhancedExportData: Codable {
    public let exportDate: Date
    public let exportSource: String
    public let notes: [EnhancedExportedNote]
    public let audioMetadata: [AudioExportMetadata]?
    public let mediaMetadata: [MediaExportMetadata]?
    public let statistics: ExportStatistics?
    public let schemaVersion: String

    public init(
        exportDate: Date,
        exportSource: String,
        notes: [EnhancedExportedNote],
        audioMetadata: [AudioExportMetadata]?,
        mediaMetadata: [MediaExportMetadata]? = nil,
        statistics: ExportStatistics? = nil,
        schemaVersion: String
    ) {
        self.exportDate = exportDate
        self.exportSource = exportSource
        self.notes = notes
        self.audioMetadata = audioMetadata
        self.mediaMetadata = mediaMetadata
        self.statistics = statistics
        self.schemaVersion = schemaVersion
    }
}

/// Enhanced exported note with all fields
public struct EnhancedExportedNote: Codable {
    public let id: String
    public let date: String
    public let text: String
    public let charCount: Int
    public let audioRecordingIds: [String]?
    public let transcriptionStatus: String?
    public let mediaAttachmentIds: [String]?
    public let deletedAt: String?
    // Additional metadata
    public let createdAt: String?
    public let lastModified: String?
    public let tags: [String]?
    public let links: [String]?
    public let location: GeoLocation?

    public init(
        id: String,
        date: String,
        text: String,
        charCount: Int,
        audioRecordingIds: [String]?,
        transcriptionStatus: String? = nil,
        mediaAttachmentIds: [String]? = nil,
        deletedAt: String? = nil,
        createdAt: String? = nil,
        lastModified: String? = nil,
        tags: [String]? = nil,
        links: [String]? = nil,
        location: GeoLocation? = nil
    ) {
        self.id = id
        self.date = date
        self.text = text
        self.charCount = charCount
        self.audioRecordingIds = audioRecordingIds
        self.transcriptionStatus = transcriptionStatus
        self.mediaAttachmentIds = mediaAttachmentIds
        self.deletedAt = deletedAt
        self.createdAt = createdAt
        self.lastModified = lastModified
        self.tags = tags
        self.links = links
        self.location = location
    }
}

/// Audio metadata for export
public struct AudioExportMetadata: Codable {
    public let id: String
    public let noteId: String
    public let fileName: String
    public let duration: Double
    public let fileSize: Int64
    public let createdAt: Date
    public let transcription: String?
    public let transcriptionLanguage: String?

    public init(
        id: String,
        noteId: String,
        fileName: String,
        duration: Double,
        fileSize: Int64,
        createdAt: Date,
        transcription: String?,
        transcriptionLanguage: String? = nil
    ) {
        self.id = id
        self.noteId = noteId
        self.fileName = fileName
        self.duration = duration
        self.fileSize = fileSize
        self.createdAt = createdAt
        self.transcription = transcription
        self.transcriptionLanguage = transcriptionLanguage
    }
}

/// Media metadata for export
public struct MediaExportMetadata: Codable {
    public let id: String
    public let noteId: String
    public let fileName: String
    public let mimeType: String
    public let fileSize: Int64
    public let createdAt: Date
    public let type: String?
    public let width: Int?
    public let height: Int?
    public let duration: Double?
    public let thumbnailFileName: String?
    public let optimizedFileName: String?

    public init(
        id: String,
        noteId: String,
        fileName: String,
        mimeType: String,
        fileSize: Int64,
        createdAt: Date,
        type: String?,
        width: Int? = nil,
        height: Int? = nil,
        duration: Double? = nil,
        thumbnailFileName: String? = nil,
        optimizedFileName: String? = nil
    ) {
        self.id = id
        self.noteId = noteId
        self.fileName = fileName
        self.mimeType = mimeType
        self.fileSize = fileSize
        self.createdAt = createdAt
        self.type = type
        self.width = width
        self.height = height
        self.duration = duration
        self.thumbnailFileName = thumbnailFileName
        self.optimizedFileName = optimizedFileName
    }
}

// MARK: - Supporting Geo Types

public struct GeoLocation: Codable {
    public let latitude: Double
    public let longitude: Double
    public let name: String?
    public init(latitude: Double, longitude: Double, name: String?) {
        self.latitude = latitude
        self.longitude = longitude
        self.name = name
    }
}
