import Foundation

/// Media validation rules for the Domain layer
public enum MediaValidationRules {
    // MARK: - File Size Limits

    public static let maxImageFileSize: Int64 = 50 * 1024 * 1024 // 50MB
    public static let maxVideoFileSize: Int64 = 500 * 1024 * 1024 // 500MB
    public static let maxTotalMediaPerNote = 10
    public static let maxMediaPerNote = 10 // Alias for consistency

    // MARK: - Supported Formats

    public static let supportedImageFormats = ["heic", "jpeg", "jpg", "png"]
    public static let supportedVideoFormats = ["mp4", "mov", "m4v"]

    // MARK: - Dimension Limits

    public static let maxImageDimension = 8192 // Max width or height in pixels
    public static let minImageDimension = 100 // Min width or height in pixels
    public static let maxVideoDuration: TimeInterval = 300 // 5 minutes

    // MARK: - Text Overlay

    public static let maxTextOverlayLength = 200

    // MARK: - Validation Methods

    /// Validate file size based on media type
    public static func validateFileSize(_ size: Int64, for type: MediaAttachment.MediaType) -> MediaValidationResult {
        switch type {
        case .image:
            if size > maxImageFileSize {
                return .failure("Image file size exceeds \(maxImageFileSize / 1024 / 1024)MB limit")
            }
        case .video:
            if size > maxVideoFileSize {
                return .failure("Video file size exceeds \(maxVideoFileSize / 1024 / 1024)MB limit")
            }
        }

        if size <= 0 {
            return .failure("Invalid file size")
        }

        return .success
    }

    /// Validate file format based on extension
    public static func validateFormat(
        _ fileName: String,
        for type: MediaAttachment.MediaType
    ) -> MediaValidationResult {
        let fileExtension = (fileName as NSString).pathExtension.lowercased()

        switch type {
        case .image:
            if !supportedImageFormats.contains(fileExtension) {
                return .failure("Unsupported image format. Supported: \(supportedImageFormats.joined(separator: ", "))")
            }
        case .video:
            if !supportedVideoFormats.contains(fileExtension) {
                return .failure("Unsupported video format. Supported: \(supportedVideoFormats.joined(separator: ", "))")
            }
        }

        return .success
    }

    /// Validate image dimensions
    public static func validateImageDimensions(width: Int, height: Int) -> MediaValidationResult {
        if width < minImageDimension || height < minImageDimension {
            return .failure("Image dimensions too small. Minimum: \(minImageDimension)x\(minImageDimension)")
        }

        if width > maxImageDimension || height > maxImageDimension {
            return .failure("Image dimensions too large. Maximum: \(maxImageDimension)x\(maxImageDimension)")
        }

        return .success
    }

    /// Validate video duration
    public static func validateVideoDuration(_ duration: TimeInterval) -> MediaValidationResult {
        if duration <= 0 {
            return .failure("Invalid video duration")
        }

        if duration > maxVideoDuration {
            return .failure("Video duration exceeds \(Int(maxVideoDuration))s limit")
        }

        return .success
    }

    /// Validate text overlay
    public static func validateTextOverlay(_ text: String?) -> MediaValidationResult {
        guard let text else { return .success }

        if text.count > maxTextOverlayLength {
            return .failure("Text overlay exceeds \(maxTextOverlayLength) character limit")
        }

        return .success
    }

    /// Validate media data before creating attachment
    public static func validateMedia(
        data: Data,
        type: MediaAttachment.MediaType,
        existingMediaCount: Int
    ) -> MediaValidationResult {
        // Check media count limit
        if existingMediaCount >= maxMediaPerNote {
            return .failure("Maximum media limit (\(maxMediaPerNote)) reached")
        }

        // Validate file size
        let size = Int64(data.count)
        if case let .failure(message) = validateFileSize(size, for: type) {
            return .failure(message)
        }

        return .success
    }

    /// Validate complete media attachment
    public static func validateMediaAttachment(_ attachment: MediaAttachment) -> MediaValidationResult {
        // Validate file size
        if case let .failure(message) = validateFileSize(attachment.fileSize, for: attachment.type) {
            return .failure(message)
        }

        // Validate format
        if case let .failure(message) = validateFormat(attachment.originalFileName, for: attachment.type) {
            return .failure(message)
        }

        // Validate dimensions for images
        if attachment.type == .image, let width = attachment.width, let height = attachment.height {
            if case let .failure(message) = validateImageDimensions(width: width, height: height) {
                return .failure(message)
            }
        }

        // Validate duration for videos
        if attachment.type == .video, let duration = attachment.duration {
            if case let .failure(message) = validateVideoDuration(duration) {
                return .failure(message)
            }
        }

        // Validate text overlay
        if case let .failure(message) = validateTextOverlay(attachment.textOverlay) {
            return .failure(message)
        }

        return .success
    }
}

/// Media validation result type
public enum MediaValidationResult {
    case success
    case failure(String)

    public var isValid: Bool {
        switch self {
        case .success: true
        case .failure: false
        }
    }

    public var errorMessage: String? {
        switch self {
        case .success: nil
        case let .failure(message): message
        }
    }
}
