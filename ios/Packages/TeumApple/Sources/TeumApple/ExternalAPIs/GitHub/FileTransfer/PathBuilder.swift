import Foundation

// MARK: - Path Builder

/// Centralized path generation for GitHub file storage
/// Supports structured paths (no legacy)
public final class PathBuilder {
    // MARK: - Path Components

    private enum PathComponent {
        static let audio = BackupConfig.FilePaths.audioDirectory
        static let media = BackupConfig.FilePaths.mediaDirectory
        static let thumbnail = BackupConfig.FilePaths.thumbnailDirectory
        static let backup = BackupConfig.FilePaths.primaryBackupFile
        static let export = "export"
        static let temp = "temp"
    }

    // MARK: - Singleton

    public static let shared = PathBuilder()

    private init() {}

    // MARK: - Audio Paths

    /// Generate path for audio file with date partitioning
    /// Format: audio/YYYY/MM/{noteId}/{fileName}
    public func audio(noteId: String, fileName: String, createdAt: Date) -> String {
        let cal = Calendar(identifier: .gregorian)
        let year = cal.component(.year, from: createdAt)
        let month = cal.component(.month, from: createdAt)
        return sanitizePath("\(PathComponent.audio)/\(year)/\(String(format: "%02d", month))/\(noteId)/\(fileName)")
    }

    // Note: Per-note audio metadata (audio/{noteId}/metadata.json) removed; using per-recording colocated metadata

    /// Generate path for a single recording metadata colocated with audio file
    /// Format: audio/YYYY/MM/{noteId}/{recordingId}.json
    public func audioRecordingMetadata(noteId: String, recordingId: String, createdAt: Date) -> String {
        let cal = Calendar(identifier: .gregorian)
        let year = cal.component(.year, from: createdAt)
        let month = cal.component(.month, from: createdAt)
        return sanitizePath("\(PathComponent.audio)/\(year)/\(String(format: "%02d", month))/\(noteId)/\(recordingId).json")
    }

    // MARK: - Media Paths

    /// Generate path for media file
    /// Format: media/{noteId}/{attachmentId}/{version}/{fileName}
    public func media(
        noteId: String,
        attachmentId: String,
        version: PathMediaVersion,
        fileName: String? = nil
    ) -> String {
        let name = fileName ?? "\(attachmentId).\(version.fileExtension)"
        return sanitizePath("\(PathComponent.media)/\(noteId)/\(attachmentId)/\(version.directoryName)/\(name)")
    }

    /// Generate path for media thumbnail
    /// Format: thumbnails/{noteId}/{attachmentId}.jpg
    public func thumbnail(noteId: String, attachmentId: String) -> String {
        sanitizePath("\(PathComponent.thumbnail)/\(noteId)/\(attachmentId).jpg")
    }

    /// Generate path for media metadata
    /// Format: media/{noteId}/{attachmentId}/metadata.json
    public func mediaMetadata(noteId: String, attachmentId: String) -> String {
        sanitizePath("\(PathComponent.media)/\(noteId)/\(attachmentId)/metadata.json")
    }

    // MARK: - Backup Paths

    /// Get the primary backup file path
    public func backup() -> String {
        PathComponent.backup
    }

    /// Generate path for incremental backup
    /// Format: backups/{timestamp}/backup.json
    public func incrementalBackup(timestamp: Date = Date()) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime]
        let timestampString = formatter.string(from: timestamp)
            .replacingOccurrences(of: ":", with: "-")
        return sanitizePath("backups/\(timestampString)/backup.json")
    }

    // MARK: - Export Paths

    /// Generate path for export file
    /// Format: export/{timestamp}/{fileName}
    public func export(fileName: String, timestamp: Date = Date()) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        let dateString = formatter.string(from: timestamp)
        return sanitizePath("\(PathComponent.export)/\(dateString)/\(fileName)")
    }

    // MARK: - Temporary Paths

    /// Generate path for temporary file
    /// Format: temp/{uuid}/{fileName}
    public func temporary(fileName: String, sessionId: String? = nil) -> String {
        let session = sessionId ?? UUID().uuidString
        return sanitizePath("\(PathComponent.temp)/\(session)/\(fileName)")
    }

    // MARK: - Notes Paths

    /// Generate path for note backup file with date partitioning
    /// Format: notes/YYYY/MM/{noteId}.enc
    public func note(noteId: UUID, date: Date) -> String {
        let cal = Calendar(identifier: .gregorian)
        let year = cal.component(.year, from: date)
        let month = cal.component(.month, from: date)
        return sanitizePath("notes/\(year)/\(String(format: "%02d", month))/\(noteId.uuidString.lowercased()).enc")
    }

    // MARK: - Path Utilities

    /// Sanitize path to ensure it's valid for GitHub
    private func sanitizePath(_ path: String) -> String {
        // Remove leading/trailing slashes
        var sanitized = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        // Replace multiple slashes with single slash
        while sanitized.contains("//") {
            sanitized = sanitized.replacingOccurrences(of: "//", with: "/")
        }

        // Remove invalid characters
        let invalidCharacters = CharacterSet(charactersIn: "\\<>:|?*\"")
        sanitized = sanitized.components(separatedBy: invalidCharacters).joined()

        // Ensure path doesn't start with dot
        if sanitized.hasPrefix(".") {
            sanitized = "_" + sanitized.dropFirst()
        }

        return sanitized
    }

    /// Extract components from a path
    public func extractComponents(from path: String) -> PathComponents? {
        let components = path.components(separatedBy: "/")

        // Legacy audio path parsing removed

        // Media path: media/{noteId}/{attachmentId}/{version}/{fileName}
        if components.count >= 5, components[0] == PathComponent.media {
            let version = PathMediaVersion(rawValue: components[3])
            return PathComponents(
                type: .media,
                noteId: components[1],
                fileName: components[4],
                attachmentId: components[2],
                version: version
            )
        }

        // Thumbnail path: thumbnails/{noteId}/{attachmentId}.jpg
        if components.count >= 3, components[0] == PathComponent.thumbnail {
            let attachmentId = components[2].replacingOccurrences(of: ".jpg", with: "")
            return PathComponents(
                type: .thumbnail,
                noteId: components[1],
                fileName: components[2],
                attachmentId: attachmentId,
                version: nil
            )
        }

        return nil
    }
}

// MARK: - Supporting Types

/// Media version for different quality levels (PathBuilder specific)
public enum PathMediaVersion: String, CaseIterable {
    case original
    case optimized
    case thumbnail

    var directoryName: String {
        rawValue
    }

    var fileExtension: String {
        switch self {
        case .original, .optimized:
            "jpg" // Default, should be overridden with actual extension
        case .thumbnail:
            "jpg"
        }
    }

    public var maxSize: Int64 {
        switch self {
        case .original:
            BackupConfig.SizeLimits.maxImageFileSize
        case .optimized:
            10 * 1024 * 1024 // 10MB
        case .thumbnail:
            BackupConfig.SizeLimits.maxThumbnailSize
        }
    }
}

/// Extracted path components
public struct PathComponents {
    public let type: PathType
    public let noteId: String
    public let fileName: String
    public let attachmentId: String?
    public let version: PathMediaVersion?

    public enum PathType {
        case audio
        case media
        case thumbnail
        case backup
        case export
        case unknown
    }
}
