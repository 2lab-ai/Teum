import Foundation

/// Processing status for media attachments
public enum MediaProcessingStatus: String, Codable, Sendable {
    case pending
    case processing
    case completed
    case failed
}

/// Represents a media attachment (image or video) associated with a DayNote
public struct MediaAttachment: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var noteId: UUID
    public let type: MediaType
    public let originalFileName: String
    public var thumbnailFileName: String?
    public var optimizedFileName: String?
    public let fileSize: Int64
    public let width: Int?
    public let height: Int?
    public let duration: TimeInterval? // For videos
    public let createdAt: Date

    // New properties for Phase 1
    public var textOverlay: String?
    public var displayOrder: Int
    public var processingStatus: MediaProcessingStatus
    public var localPath: String? // Temporary path for unsaved media

    public enum MediaType: String, Codable, Equatable, Sendable {
        case image
        case video
    }

    public init(
        id: UUID = UUID(),
        noteId: UUID,
        type: MediaType,
        originalFileName: String,
        thumbnailFileName: String? = nil,
        optimizedFileName: String? = nil,
        fileSize: Int64,
        width: Int? = nil,
        height: Int? = nil,
        duration: TimeInterval? = nil,
        createdAt: Date = Date(),
        textOverlay: String? = nil,
        displayOrder: Int = 0,
        processingStatus: MediaProcessingStatus = .completed,
        localPath: String? = nil
    ) {
        self.id = id
        self.noteId = noteId
        self.type = type
        self.originalFileName = originalFileName
        self.thumbnailFileName = thumbnailFileName
        self.optimizedFileName = optimizedFileName
        self.fileSize = fileSize
        self.width = width
        self.height = height
        self.duration = duration
        self.createdAt = createdAt
        self.textOverlay = textOverlay
        self.displayOrder = displayOrder
        self.processingStatus = processingStatus
        self.localPath = localPath
    }
}
