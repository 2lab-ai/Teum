import TeumCore
import Foundation
import os.log

/// Service responsible for file-based media storage operations
public class MediaStorageService {
    // MARK: - Properties

    private let fileManager: FileManager
    private let documentsDirectory: URL
    private let mediaDirectory: URL
    private let thumbnailDirectory: URL
    private let optimizedDirectory: URL
    private let logger = Logger(subsystem: "com.mono.infrastructure", category: "MediaStorage")

    // MARK: - Initialization

    public init(fileManager: FileManager = .default, documentsDirectory: URL? = nil) {
        self.fileManager = fileManager
        self.documentsDirectory = documentsDirectory ??
            StorageLocation.documents(using: fileManager)

        // Set up directory structure: Documents/Media/{Original, Thumbnails, Optimized}
        mediaDirectory = self.documentsDirectory.appendingPathComponent("Media/Original")
        thumbnailDirectory = self.documentsDirectory.appendingPathComponent("Media/Thumbnails")
        optimizedDirectory = self.documentsDirectory.appendingPathComponent("Media/Optimized")

        createDirectoriesIfNeeded()
    }

    // MARK: - Directory Management

    private func createDirectoriesIfNeeded() {
        do {
            try fileManager.createDirectory(at: mediaDirectory, withIntermediateDirectories: true, attributes: nil)
            try fileManager.createDirectory(at: thumbnailDirectory, withIntermediateDirectories: true, attributes: nil)
            try fileManager.createDirectory(at: optimizedDirectory, withIntermediateDirectories: true, attributes: nil)
            logger.info("Media directories created successfully")
        } catch {
            logger.error("Failed to create media directories: \(error.localizedDescription)")
        }
    }

    // MARK: - Save Operations

    /// Save original media data
    public func saveOriginal(data: Data, fileName: String) async throws -> URL {
        let url = mediaDirectory.appendingPathComponent(fileName)

        do {
            try data.write(to: url, options: .atomic)
            logger.info("Saved original media: \(fileName), size: \(data.count) bytes")
            return url
        } catch {
            logger.error("Failed to save original media: \(error.localizedDescription)")
            throw MediaStorageError.saveFailed(error.localizedDescription)
        }
    }

    /// Save thumbnail data
    public func saveThumbnail(data: Data, fileName: String) async throws -> URL {
        let url = thumbnailDirectory.appendingPathComponent(fileName)

        do {
            try data.write(to: url, options: .atomic)
            logger.info("Saved thumbnail: \(fileName), size: \(data.count) bytes")
            return url
        } catch {
            logger.error("Failed to save thumbnail: \(error.localizedDescription)")
            throw MediaStorageError.saveFailed(error.localizedDescription)
        }
    }

    /// Save optimized media data
    public func saveOptimized(data: Data, fileName: String) async throws -> URL {
        let url = optimizedDirectory.appendingPathComponent(fileName)

        do {
            try data.write(to: url, options: .atomic)
            logger.info("Saved optimized media: \(fileName), size: \(data.count) bytes")
            return url
        } catch {
            logger.error("Failed to save optimized media: \(error.localizedDescription)")
            throw MediaStorageError.saveFailed(error.localizedDescription)
        }
    }

    /// Copy file from source URL to media storage
    public func copyToStorage(from sourceURL: URL, fileName: String, version: MediaVersion) async throws -> URL {
        let destinationURL: URL = switch version {
        case .original:
            mediaDirectory.appendingPathComponent(fileName)
        case .thumbnail:
            thumbnailDirectory.appendingPathComponent(fileName)
        case .optimized:
            optimizedDirectory.appendingPathComponent(fileName)
        }

        do {
            if fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.removeItem(at: destinationURL)
            }
            try fileManager.copyItem(at: sourceURL, to: destinationURL)
            logger.info("Copied file to storage: \(fileName)")
            return destinationURL
        } catch {
            logger.error("Failed to copy file to storage: \(error.localizedDescription)")
            throw MediaStorageError.copyFailed(error.localizedDescription)
        }
    }

    // MARK: - Retrieve Operations

    /// Get URL for stored media file
    public func getMediaURL(fileName: String, version: MediaVersion) -> URL? {
        let url: URL = switch version {
        case .original:
            mediaDirectory.appendingPathComponent(fileName)
        case .thumbnail:
            thumbnailDirectory.appendingPathComponent(fileName)
        case .optimized:
            optimizedDirectory.appendingPathComponent(fileName)
        }

        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    /// Load media data
    public func loadMediaData(fileName: String, version: MediaVersion) async throws -> Data {
        guard let url = getMediaURL(fileName: fileName, version: version) else {
            throw MediaStorageError.fileNotFound(fileName)
        }

        do {
            let data = try Data(contentsOf: url)
            logger.info("Loaded media data: \(fileName), version: \(String(describing: version))")
            return data
        } catch {
            logger.error("Failed to load media data: \(error.localizedDescription)")
            throw MediaStorageError.loadFailed(error.localizedDescription)
        }
    }

    /// Check if media file exists
    public func fileExists(fileName: String, version: MediaVersion) -> Bool {
        getMediaURL(fileName: fileName, version: version) != nil
    }

    // MARK: - Delete Operations

    /// Delete media file
    public func deleteMedia(fileName: String, version: MediaVersion) async throws {
        guard let url = getMediaURL(fileName: fileName, version: version) else {
            logger.warning("Attempted to delete non-existent file: \(fileName)")
            return
        }

        do {
            try fileManager.removeItem(at: url)
            logger.info("Deleted media file: \(fileName), version: \(String(describing: version))")
        } catch {
            logger.error("Failed to delete media file: \(error.localizedDescription)")
            throw MediaStorageError.deleteFailed(error.localizedDescription)
        }
    }

    /// Delete all versions of a media attachment
    public func deleteAllVersions(attachment: MediaAttachment) async throws {
        // Delete original
        try await deleteMedia(fileName: attachment.originalFileName, version: .original)

        // Delete thumbnail if exists
        if let thumbnailFileName = attachment.thumbnailFileName {
            try await deleteMedia(fileName: thumbnailFileName, version: .thumbnail)
        }

        // Delete optimized if exists
        if let optimizedFileName = attachment.optimizedFileName {
            try await deleteMedia(fileName: optimizedFileName, version: .optimized)
        }

        logger.info("Deleted all versions for attachment: \(attachment.id)")
    }

    // MARK: - File Management

    /// Get file attributes
    public func getFileAttributes(fileName: String, version: MediaVersion) async throws -> [FileAttributeKey: Any] {
        guard let url = getMediaURL(fileName: fileName, version: version) else {
            throw MediaStorageError.fileNotFound(fileName)
        }

        do {
            return try fileManager.attributesOfItem(atPath: url.path)
        } catch {
            logger.error("Failed to get file attributes: \(error.localizedDescription)")
            throw MediaStorageError.attributesFailed(error.localizedDescription)
        }
    }

    /// Get file size
    public func getFileSize(fileName: String, version: MediaVersion) async throws -> Int64 {
        let attributes = try await getFileAttributes(fileName: fileName, version: version)
        return attributes[.size] as? Int64 ?? 0
    }

    /// Clean up orphaned files (files not referenced by any attachment)
    public func cleanupOrphanedFiles(validFileNames: Set<String>) async throws {
        let allDirectories = [
            (mediaDirectory, "original"),
            (thumbnailDirectory, "thumbnail"),
            (optimizedDirectory, "optimized"),
        ]

        var deletedCount = 0

        for (directory, versionName) in allDirectories {
            do {
                let files = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)

                for fileURL in files {
                    let fileName = fileURL.lastPathComponent
                    if !validFileNames.contains(fileName) {
                        try fileManager.removeItem(at: fileURL)
                        deletedCount += 1
                        logger.info("Deleted orphaned file: \(fileName) from \(versionName)")
                    }
                }
            } catch {
                logger.error("Failed to clean up \(versionName) directory: \(error.localizedDescription)")
            }
        }

        if deletedCount > 0 {
            logger.info("Cleaned up \(deletedCount) orphaned files")
        }
    }

    /// Get storage size for all media
    public func getTotalStorageSize() async throws -> Int64 {
        var totalSize: Int64 = 0

        let directories = [mediaDirectory, thumbnailDirectory, optimizedDirectory]

        for directory in directories {
            if let enumerator = fileManager.enumerator(at: directory, includingPropertiesForKeys: [.fileSizeKey]) {
                for case let fileURL as URL in enumerator {
                    let attributes = try fileURL.resourceValues(forKeys: [.fileSizeKey])
                    totalSize += Int64(attributes.fileSize ?? 0)
                }
            }
        }

        logger.info("Total media storage size: \(totalSize) bytes")
        return totalSize
    }
}

// MARK: - Error Types

public enum MediaStorageError: LocalizedError {
    case saveFailed(String)
    case loadFailed(String)
    case copyFailed(String)
    case deleteFailed(String)
    case fileNotFound(String)
    case attributesFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .saveFailed(message):
            "Failed to save media: \(message)"
        case let .loadFailed(message):
            "Failed to load media: \(message)"
        case let .copyFailed(message):
            "Failed to copy media: \(message)"
        case let .deleteFailed(message):
            "Failed to delete media: \(message)"
        case let .fileNotFound(fileName):
            "Media file not found: \(fileName)"
        case let .attributesFailed(message):
            "Failed to get file attributes: \(message)"
        }
    }
}
