//
//  IMediaDomainService.swift
//  Domain
//
//  L1 Domain Layer - Media Domain Service Interface
//  This interface defines domain-level media operations with validation

import Foundation

/// Error type for media domain operations
public enum MediaDomainError: LocalizedError {
    case validationFailed(String)
    case attachmentLimitExceeded
    case unsupportedFormat

    public var errorDescription: String? {
        switch self {
        case let .validationFailed(message):
            message
        case .attachmentLimitExceeded:
            "Maximum number of attachments exceeded"
        case .unsupportedFormat:
            "Unsupported media format"
        }
    }
}

/// Media metadata for creating attachments
public struct MediaMetadata {
    public let originalFileName: String
    public let fileSize: Int64
    public let width: Int?
    public let height: Int?
    public let duration: TimeInterval?

    public init(
        originalFileName: String,
        fileSize: Int64,
        width: Int? = nil,
        height: Int? = nil,
        duration: TimeInterval? = nil
    ) {
        self.originalFileName = originalFileName
        self.fileSize = fileSize
        self.width = width
        self.height = height
        self.duration = duration
    }
}

/// Domain service interface for media operations
public protocol IMediaDomainService {
    /// Validate a media attachment before processing
    func validateAttachment(_ attachment: MediaAttachment) -> MediaValidationResult

    /// Check if a note can accept more media attachments
    func canAddMediaToNote(noteId: UUID, currentAttachmentCount: Int) -> Bool

    /// Sort media attachments by display order
    func sortAttachmentsByDisplayOrder(_ attachments: [MediaAttachment]) -> [MediaAttachment]

    /// Get the next display order for a note's attachments
    func getNextDisplayOrder(for attachments: [MediaAttachment]) -> Int

    /// Update text overlay for an attachment
    func updateTextOverlay(for attachment: inout MediaAttachment, text: String?) -> MediaValidationResult

    /// Check if a file extension is supported
    func isSupportedFormat(fileName: String, type: MediaAttachment.MediaType) -> Bool

    /// Get file size limit for media type
    func getFileSizeLimit(for type: MediaAttachment.MediaType) -> Int64

    /// Create a new media attachment with validation
    func createMediaAttachment(
        noteId: UUID,
        type: MediaAttachment.MediaType,
        metadata: MediaMetadata
    ) -> Result<MediaAttachment, MediaDomainError>
}
