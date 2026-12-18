import TeumCore
import Foundation

/// Concrete implementation of the media domain service
public class MediaDomainService: IMediaDomainService {
    public init() {}

    public func validateAttachment(_ attachment: MediaAttachment) -> MediaValidationResult {
        MediaValidationRules.validateMediaAttachment(attachment)
    }

    public func canAddMediaToNote(noteId _: UUID, currentAttachmentCount: Int) -> Bool {
        currentAttachmentCount < MediaValidationRules.maxTotalMediaPerNote
    }

    public func sortAttachmentsByDisplayOrder(_ attachments: [MediaAttachment]) -> [MediaAttachment] {
        attachments.sorted { $0.displayOrder < $1.displayOrder }
    }

    public func getNextDisplayOrder(for attachments: [MediaAttachment]) -> Int {
        let maxOrder = attachments.map(\.displayOrder).max() ?? -1
        return maxOrder + 1
    }

    public func updateTextOverlay(for attachment: inout MediaAttachment, text: String?) -> MediaValidationResult {
        // Validate text overlay
        let validationResult = MediaValidationRules.validateTextOverlay(text)
        if case .success = validationResult {
            attachment.textOverlay = text
        }
        return validationResult
    }

    public func isSupportedFormat(fileName: String, type: MediaAttachment.MediaType) -> Bool {
        let fileExtension = (fileName as NSString).pathExtension.lowercased()

        switch type {
        case .image:
            return MediaValidationRules.supportedImageFormats.contains(fileExtension)
        case .video:
            return MediaValidationRules.supportedVideoFormats.contains(fileExtension)
        }
    }

    public func getFileSizeLimit(for type: MediaAttachment.MediaType) -> Int64 {
        switch type {
        case .image:
            MediaValidationRules.maxImageFileSize
        case .video:
            MediaValidationRules.maxVideoFileSize
        }
    }

    public func createMediaAttachment(
        noteId: UUID,
        type: MediaAttachment.MediaType,
        metadata: MediaMetadata
    ) -> Result<MediaAttachment, MediaDomainError> {
        // Validate file size
        if case let .failure(message) = MediaValidationRules.validateFileSize(metadata.fileSize, for: type) {
            return .failure(.validationFailed(message))
        }

        // Validate format
        if case let .failure(message) = MediaValidationRules.validateFormat(metadata.originalFileName, for: type) {
            return .failure(.validationFailed(message))
        }

        // Validate dimensions for images
        if type == .image, let width = metadata.width, let height = metadata.height {
            if case let .failure(message) = MediaValidationRules.validateImageDimensions(width: width, height: height) {
                return .failure(.validationFailed(message))
            }
        }

        // Validate duration for videos
        if type == .video, let duration = metadata.duration {
            if case let .failure(message) = MediaValidationRules.validateVideoDuration(duration) {
                return .failure(.validationFailed(message))
            }
        }

        // Create the attachment
        let attachment = MediaAttachment(
            noteId: noteId,
            type: type,
            originalFileName: metadata.originalFileName,
            fileSize: metadata.fileSize,
            width: metadata.width,
            height: metadata.height,
            duration: metadata.duration
        )

        return .success(attachment)
    }
}
