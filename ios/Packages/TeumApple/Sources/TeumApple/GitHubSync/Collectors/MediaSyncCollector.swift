#if os(iOS) && !EXTENSION
    import Combine
    import CryptoKit
    import TeumCore
    import Foundation

    /// Collects and prepares media files for GitHub synchronization with hash-based deduplication
    public final class MediaSyncCollector {
        // MARK: - Constants

        /// File size limits
        private enum SizeLimit {
            static let warningThreshold: Int64 = 50 * 1024 * 1024 // 50MB
            static let blockingThreshold: Int64 = 100 * 1024 * 1024 // 100MB
        }

        // MARK: - Properties

        private let pathBuilder: PathBuilder
        private let fileManager: FileManager
        private let mediaService: IMediaService?

        /// Cache for computed hashes to avoid recalculation
        private let hashCache = NSCache<NSURL, NSString>()

        /// Track failed uploads for error reporting
        private var failedUploads: [(fileName: String, error: Error)] = []
        private var totalMediaCount: Int = 0

        // MARK: - Initialization

        public init(
            mediaService: IMediaService? = nil,
            pathBuilder: PathBuilder = .shared,
            fileManager: FileManager = .default
        ) {
            self.mediaService = mediaService
            self.pathBuilder = pathBuilder
            self.fileManager = fileManager
        }

        // MARK: - Public Methods

        /// Get the number of failed uploads
        public func getFailedUploadsCount() -> Int {
            failedUploads.count
        }

        /// Get the total number of media files attempted
        public func getTotalMediaCount() -> Int {
            totalMediaCount
        }

        /// Get the names of failed files
        public func getFailedFileNames() -> [String] {
            failedUploads.map(\.fileName)
        }

        /// Reset failure tracking
        public func resetFailureTracking() {
            failedUploads.removeAll()
            totalMediaCount = 0
        }

        /// Collect media files with hash-based deduplication
        /// - Parameters:
        ///   - notes: Notes containing media attachments
        ///   - includeAllVersions: Whether to include all media versions
        /// - Returns: Collection result with tasks and manifest data
        public func collectMediaWithDeduplication(
            for notes: [DayNote]
        ) async throws -> MediaCollectionResult {
            guard let mediaService else {
                throw MediaSyncError.serviceUnavailable
            }

            var tasks: [TransferTask] = []
            var manifest = MediaSyncManifest()
            var processedHashes = Set<String>()
            var warnings: [MediaSyncWarning] = []

            // Reset tracking for this collection
            resetFailureTracking()

            for note in notes {
                guard note.hasMediaAttachments,
                      let attachmentIds = note.mediaAttachmentIds
                else {
                    continue
                }

                let attachments = mediaService.getAttachments(for: note.id)

                for attachment in attachments {
                    guard attachmentIds.contains(attachment.id) else { continue }

                    // Process only original version; optimized/thumbnail are derived locally on restore
                    let versions: [TeumCore.MediaVersion] = [.original]

                    for version in versions {
                        guard let localURL = mediaService.getMediaURL(for: attachment, version: version),
                              fileManager.fileExists(atPath: localURL.path)
                        else {
                            continue
                        }

                        // Track that we're attempting to sync this media file
                        totalMediaCount += 1

                        // Check file size
                        let attributes = try fileManager.attributesOfItem(atPath: localURL.path)
                        let fileSize = attributes[.size] as? Int64 ?? 0

                        // Handle size limits
                        if fileSize > SizeLimit.blockingThreshold {
                            warnings.append(.fileTooLarge(
                                attachment: attachment,
                                size: fileSize,
                                blocked: true
                            ))
                            MonoLogger.sync.error("Media file blocked (too large): \(attachment.originalFileName) (\(fileSize) bytes)")
                            continue // Skip this file
                        } else if fileSize > SizeLimit.warningThreshold {
                            warnings.append(.fileTooLarge(
                                attachment: attachment,
                                size: fileSize,
                                blocked: false
                            ))
                            MonoLogger.sync.warning("Large media file: \(attachment.originalFileName) (\(fileSize) bytes)")
                        }

                        // Calculate SHA-256 hash
                        let hash = try await calculateSHA256(for: localURL)

                        // Check for duplicates
                        if processedHashes.contains(hash) {
                            // File already processed, just update manifest
                            manifest.addDuplicateReference(
                                noteId: note.id,
                                attachmentId: attachment.id,
                                version: version,
                                hash: hash
                            )
                            MonoLogger.sync.info("Duplicate media detected (hash: \(hash.prefix(8))...)")
                            continue
                        }

                        processedHashes.insert(hash)

                        // Create remote path using hash-based structure
                        let remotePath = createHashBasedPath(
                            hash: hash,
                            attachment: attachment,
                            version: version
                        )

                        // Create transfer task
                        let task = TransferTask(
                            fileType: version == .thumbnail ? .thumbnail : .media,
                            localPath: localURL,
                            remotePath: remotePath,
                            size: fileSize,
                            priority: priorityForVersion(version),
                            metadata: [
                                "noteId": note.id.uuidString,
                                "attachmentId": attachment.id.uuidString,
                                "hash": hash,
                                "version": versionString(version),
                                "originalFileName": attachment.originalFileName,
                                "mediaType": attachment.type.rawValue,
                                "fileSize": fileSize,
                                "createdAt": ISO8601DateFormatter().string(from: attachment.createdAt),
                            ]
                        )

                        tasks.append(task)

                        // Update manifest
                        manifest.addMediaEntry(
                            noteId: note.id,
                            attachmentId: attachment.id,
                            version: version,
                            hash: hash,
                            remotePath: remotePath,
                            originalFileName: attachment.originalFileName,
                            fileSize: fileSize
                        )
                    }

                    // Add text overlay if present
                    if let textOverlay = attachment.textOverlay {
                        manifest.addTextOverlay(
                            attachmentId: attachment.id,
                            text: textOverlay
                        )
                    }
                }
            }

            // Create manifest file task
            if !manifest.isEmpty {
                let manifestTask = try createManifestTask(manifest)
                tasks.append(manifestTask)
            }

            return MediaCollectionResult(
                tasks: tasks,
                manifest: manifest,
                warnings: warnings,
                stats: MediaSyncStats(
                    totalFiles: tasks.count,
                    totalSize: tasks.reduce(0) { $0 + $1.size },
                    uniqueHashes: processedHashes.count,
                    duplicatesFound: manifest.duplicateCount,
                    largeFilesWarned: warnings.filter { if case .fileTooLarge(_, _, false) = $0 { true } else { false } }.count,
                    filesBlocked: warnings.filter { if case .fileTooLarge(_, _, true) = $0 { true } else { false } }.count
                )
            )
        }

        // MARK: - Private Methods

        /// Calculate SHA-256 hash for a file
        private func calculateSHA256(for url: URL) async throws -> String {
            // Check cache first
            if let cachedHash = hashCache.object(forKey: url as NSURL) {
                return cachedHash as String
            }

            let hash = try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    do {
                        let handle = try FileHandle(forReadingFrom: url)
                        defer { handle.closeFile() }

                        var hasher = SHA256()
                        let bufferSize = 64 * 1024 // 64KB chunks

                        while true {
                            let data = handle.readData(ofLength: bufferSize)
                            if data.isEmpty { break }
                            hasher.update(data: data)
                        }

                        let digest = hasher.finalize()
                        let computed = digest.compactMap { String(format: "%02x", $0) }.joined()

                        continuation.resume(returning: computed)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }

            // Cache the result after computation to avoid capturing self in @Sendable closure
            hashCache.setObject(hash as NSString, forKey: url as NSURL)
            return hash
        }

        /// Create hash-based remote path
        private func createHashBasedPath(
            hash: String,
            attachment: MediaAttachment,
            version: TeumCore.MediaVersion
        ) -> String {
            let date = attachment.createdAt
            let calendar = Calendar.current
            let year = calendar.component(.year, from: date)
            let month = calendar.component(.month, from: date)

            // Extract file extension
            let fileExtension = (attachment.originalFileName as NSString).pathExtension.lowercased()

            // Create path: media/YYYY/MM/{hash}.{ext}
            // Version suffix for non-original versions
            let versionSuffix = switch version {
            case .original:
                ""
            case .optimized:
                "_opt"
            case .thumbnail:
                "_thumb"
            }

            return "media/\(year)/\(String(format: "%02d", month))/\(hash)\(versionSuffix).\(fileExtension)"
        }

        /// Create manifest file task
        private func createManifestTask(_ manifest: MediaSyncManifest) throws -> TransferTask {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601

            let manifestData = try encoder.encode(manifest)

            return TransferTask(
                fileType: .manifest,
                remotePath: ".2lab-manifest.json",
                data: manifestData,
                size: Int64(manifestData.count),
                priority: .high, // Manifest should be synced first
                metadata: [
                    "type": "manifest",
                    "version": manifest.version,
                    "createdAt": ISO8601DateFormatter().string(from: Date()),
                ]
            )
        }

        private func priorityForVersion(_ version: TeumCore.MediaVersion) -> TransferTask.Priority {
            switch version {
            case .original:
                .normal
            case .optimized:
                .high // Optimized is what users see most
            case .thumbnail:
                .low
            }
        }

        private func versionString(_ version: TeumCore.MediaVersion) -> String {
            switch version {
            case .original:
                "original"
            case .optimized:
                "optimized"
            case .thumbnail:
                "thumbnail"
            }
        }
    }

    // MARK: - Supporting Types

    /// Result of media collection with deduplication
    public struct MediaCollectionResult {
        public let tasks: [TransferTask]
        public let manifest: MediaSyncManifest
        public let warnings: [MediaSyncWarning]
        public let stats: MediaSyncStats
    }

    /// Statistics for media sync
    public struct MediaSyncStats {
        public let totalFiles: Int
        public let totalSize: Int64
        public let uniqueHashes: Int
        public let duplicatesFound: Int
        public let largeFilesWarned: Int
        public let filesBlocked: Int

        public var formattedSize: String {
            let formatter = ByteCountFormatter()
            formatter.countStyle = .file
            return formatter.string(fromByteCount: totalSize)
        }
    }

    /// Warnings during media sync
    public enum MediaSyncWarning {
        case fileTooLarge(attachment: MediaAttachment, size: Int64, blocked: Bool)
        case corruptFile(attachment: MediaAttachment, error: Error)
        case missingFile(attachment: MediaAttachment, version: TeumCore.MediaVersion)

        public var message: String {
            switch self {
            case let .fileTooLarge(attachment, size, blocked):
                let formatter = ByteCountFormatter()
                let sizeStr = formatter.string(fromByteCount: size)
                return blocked
                    ? "File '\(attachment.originalFileName)' blocked (size: \(sizeStr))"
                    : "Large file warning: '\(attachment.originalFileName)' (size: \(sizeStr))"
            case let .corruptFile(attachment, error):
                return "Corrupt file: '\(attachment.originalFileName)' - \(error.localizedDescription)"
            case let .missingFile(attachment, version):
                return "Missing \(version) version for '\(attachment.originalFileName)'"
            }
        }
    }

    /// Errors specific to media sync
    public enum MediaSyncError: LocalizedError {
        case serviceUnavailable
        case hashCalculationFailed(Error)
        case manifestCreationFailed(Error)

        public var errorDescription: String? {
            switch self {
            case .serviceUnavailable:
                "Media service is not available"
            case let .hashCalculationFailed(error):
                "Failed to calculate file hash: \(error.localizedDescription)"
            case let .manifestCreationFailed(error):
                "Failed to create sync manifest: \(error.localizedDescription)"
            }
        }
    }

#endif
