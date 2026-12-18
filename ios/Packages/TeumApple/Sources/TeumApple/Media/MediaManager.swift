import TeumCore
import Foundation
#if canImport(Photos)
    import Photos
#endif
#if canImport(PhotosUI)
    import PhotosUI
#endif
#if canImport(UIKit)
    import UIKit
    import ImageIO
    import UniformTypeIdentifiers
#endif
import os.log

#if canImport(UIKit)
    /// Manages media attachments for notes (iOS-only)
    public class MediaManager: ObservableObject, IMediaManager, IMediaService {
        @Published public var mediaAttachments: [UUID: MediaAttachment] = [:]
        @Published public var isProcessing = false
        @Published public var lastError: MediaError?

        private let fileManager: FileManager
        private let documentsDirectory: URL
        private let mediaDirectory: URL
        private let thumbnailDirectory: URL
        private let optimizedDirectory: URL
        private let cache = NSCache<NSString, UIImage>()
        private let taskQueue = DispatchQueue(label: "MediaManager.ImageTasks")
        private var imageTasks: [String: Task<UIImage?, Never>] = [:]

        public enum MediaError: LocalizedError {
            case saveError(String)
            case loadError(String)
            case optimizationError(String)
            case permissionDenied

            public var errorDescription: String? {
                switch self {
                case let .saveError(message):
                    "Failed to save media: \(message)"
                case let .loadError(message):
                    "Failed to load media: \(message)"
                case let .optimizationError(message):
                    "Failed to optimize media: \(message)"
                case .permissionDenied:
                    "Permission denied to access media"
                }
            }
        }

        public init() {
            fileManager = .default
            let documentsPath = StorageLocation.documents(using: fileManager)
            documentsDirectory = documentsPath
            mediaDirectory = documentsPath.appendingPathComponent("Media/Original")
            thumbnailDirectory = documentsPath.appendingPathComponent("Media/Thumbnails")
            optimizedDirectory = documentsPath.appendingPathComponent("Media/Optimized")
            createDirectoriesIfNeeded()
            loadMediaAttachments()
            cache.countLimit = 200
        }

        /// Testability: inject file manager and base documents directory
        public init(fileManager: FileManager, documentsDirectory: URL, loadExisting: Bool = true) {
            self.fileManager = fileManager
            self.documentsDirectory = documentsDirectory
            mediaDirectory = documentsDirectory.appendingPathComponent("Media/Original")
            thumbnailDirectory = documentsDirectory.appendingPathComponent("Media/Thumbnails")
            optimizedDirectory = documentsDirectory.appendingPathComponent("Media/Optimized")
            createDirectoriesIfNeeded()
            if loadExisting { loadMediaAttachments() }
        }

        private func createDirectoriesIfNeeded() {
            do {
                try fileManager.createDirectory(at: mediaDirectory, withIntermediateDirectories: true, attributes: nil)
                try fileManager.createDirectory(at: thumbnailDirectory, withIntermediateDirectories: true, attributes: nil)
                try fileManager.createDirectory(at: optimizedDirectory, withIntermediateDirectories: true, attributes: nil)
            } catch {
                os_log(.error, "Failed to create media directories: %{public}@", error.localizedDescription)
            }
        }

        // MARK: - Public Methods

        public func addImageAttachment(to noteId: UUID, image: UIImage) async throws -> MediaAttachment {
            guard let bytes = image.jpegData(compressionQuality: 1) else {
                throw MediaError.saveError("Cannot encode image")
            }
            return try await addImageAttachment(to: noteId, originalData: bytes, displayOrder: 0)
        }

        /// Keep the original format and transparency. Generate bounded previews
        /// off the main thread, then publish only a durable index entry.
        @MainActor
        public func addImageAttachment(
            to noteId: UUID, originalData: Data, displayOrder: Int
        ) async throws -> MediaAttachment {
            isProcessing = true
            defer { isProcessing = false }

            let id = UUID()
            let directories = (mediaDirectory, thumbnailDirectory, optimizedDirectory)
            let record = try await Task.detached(priority: .userInitiated) {
                guard let source = CGImageSourceCreateWithData(originalData as CFData, nil),
                      let type = CGImageSourceGetType(source),
                      let ext = UTType(type as String)?.preferredFilenameExtension,
                      let image = UIImage(data: originalData) else {
                    throw MediaError.loadError("Unsupported image")
                }
                func preview(_ size: Int) throws -> Data {
                    let options: [CFString: Any] = [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: size
                    ]
                    guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                          let data = UIImage(cgImage: cg).jpegData(compressionQuality: 0.85) else {
                        throw MediaError.optimizationError("Cannot create preview")
                    }
                    return data
                }
                let original = directories.0.appendingPathComponent("\(id)_original.\(ext)")
                let thumb = directories.1.appendingPathComponent("\(id)_thumb.jpg")
                let optimized = directories.2.appendingPathComponent("\(id)_optimized.jpg")
                do {
                    try originalData.write(to: original, options: .atomic)
                    try preview(240).write(to: thumb, options: .atomic)
                    try preview(1920).write(to: optimized, options: .atomic)
                } catch {
                    for url in [original, thumb, optimized] { try? FileManager.default.removeItem(at: url) }
                    throw error
                }
                return MediaAttachment(
                    id: id, noteId: noteId, type: .image,
                    originalFileName: original.lastPathComponent,
                    thumbnailFileName: thumb.lastPathComponent,
                    optimizedFileName: optimized.lastPathComponent,
                    fileSize: Int64(originalData.count),
                    width: Int(image.size.width), height: Int(image.size.height),
                    displayOrder: displayOrder
                )
            }.value
            var records = mediaAttachments
            records[id] = record
            do {
                try persist(records)
            } catch {
                for version: MediaVersion in [.original, .thumbnail, .optimized] {
                    if let url = getMediaURL(for: record, version: version) { try? fileManager.removeItem(at: url) }
                }
                throw error
            }
            mediaAttachments = records
            return record
        }

        /// Add a video attachment to a note
        public func addVideoAttachment(to noteId: UUID, videoURL: URL) async throws -> MediaAttachment {
            isProcessing = true
            defer { isProcessing = false }

            let attachmentId = UUID()
            let fileExtension = videoURL.pathExtension.lowercased()
            let originalFileName = "\(attachmentId.uuidString)_original.\(fileExtension)"

            // Copy video to media directory
            let originalURL = mediaDirectory.appendingPathComponent(originalFileName)
            try fileManager.copyItem(at: videoURL, to: originalURL)

            // Get file size
            let fileAttributes = try fileManager.attributesOfItem(atPath: originalURL.path)
            let fileSize = fileAttributes[.size] as? Int64 ?? 0

            // Future Enhancement: Generate video thumbnail (requires AVFoundation)

            // Create attachment record
            let attachment = MediaAttachment(
                id: attachmentId,
                noteId: noteId,
                type: .video,
                originalFileName: originalFileName,
                thumbnailFileName: nil,
                optimizedFileName: nil,
                fileSize: fileSize,
                width: nil,
                height: nil,
                duration: nil
            )

            // Store attachment
            mediaAttachments[attachmentId] = attachment
            saveMediaAttachments()

            return attachment
        }

        /// Get media attachments for a specific note
        public func getAttachments(for noteId: UUID) -> [MediaAttachment] {
            mediaAttachments.values.filter { $0.noteId == noteId }.sorted { $0.displayOrder < $1.displayOrder }
        }

        /// Get the URL for a media file
        public func getMediaURL(for attachment: MediaAttachment, version: MediaVersion) -> URL? {
            // First, try to get the attachment from our stored collection for the most up-to-date info
            let storedAttachment = mediaAttachments[attachment.id] ?? attachment

            switch version {
            case .original:
                // Primary: Check if the file exists at the expected location using the stored filename
                let url = mediaDirectory.appendingPathComponent(storedAttachment.originalFileName)
                if fileManager.fileExists(atPath: url.path) {
                    return url
                }

                // Secondary: Try standard naming pattern
                let standardUrl = mediaDirectory.appendingPathComponent("\(storedAttachment.id.uuidString)_original.jpg")
                if fileManager.fileExists(atPath: standardUrl.path) {
                    // Create a new attachment with the corrected filename
                    let updatedAttachment = MediaAttachment(
                        id: storedAttachment.id,
                        noteId: storedAttachment.noteId,
                        type: storedAttachment.type,
                        originalFileName: "\(storedAttachment.id.uuidString)_original.jpg",
                        thumbnailFileName: storedAttachment.thumbnailFileName,
                        optimizedFileName: storedAttachment.optimizedFileName,
                        fileSize: storedAttachment.fileSize,
                        width: storedAttachment.width,
                        height: storedAttachment.height,
                        duration: storedAttachment.duration,
                        createdAt: storedAttachment.createdAt,
                        textOverlay: storedAttachment.textOverlay,
                        displayOrder: storedAttachment.displayOrder,
                        processingStatus: storedAttachment.processingStatus,
                        localPath: storedAttachment.localPath
                    )
                    mediaAttachments[storedAttachment.id] = updatedAttachment
                    saveMediaAttachments()
                    return standardUrl
                }

                // No legacy naming/location probes per zero‑compat policy
                return nil

            case .thumbnail:
                guard let thumbnailName = storedAttachment.thumbnailFileName else { return nil }
                let url = thumbnailDirectory.appendingPathComponent(thumbnailName)
                if fileManager.fileExists(atPath: url.path) {
                    return url
                }
                // No legacy default naming probes
                return nil

            case .optimized:
                if let optimizedName = storedAttachment.optimizedFileName {
                    let url = optimizedDirectory.appendingPathComponent(optimizedName)
                    if fileManager.fileExists(atPath: url.path) {
                        return url
                    }
                    // No legacy default naming probes
                }
                // Fall back to original if optimized doesn't exist
                return getMediaURL(for: storedAttachment, version: .original)
            }
        }

        // MARK: - Image Loading (centralized with cache/cancellation)

        /// Load an image for the given attachment trying versions in order, using an in-memory cache and cancellable tasks.
        public func loadImage(for attachment: MediaAttachment, preferredVersions: [MediaVersion]) async -> UIImage? {
            for version in preferredVersions {
                let key = cacheKey(for: attachment.id, version: version)
                if let cached = cache.object(forKey: key as NSString) {
                    return cached
                }

                guard let url = getMediaURL(for: attachment, version: version) else { continue }

                // De-duplicate concurrent loads per key
                let task: Task<UIImage?, Never> = taskQueue.sync {
                    if let existing = imageTasks[key] { return existing }
                    let newTask = Task.detached(priority: .utility) { () -> UIImage? in
                        guard let data = try? Data(contentsOf: url), let image = UIImage(data: data) else { return nil }
                        return image
                    }
                    imageTasks[key] = newTask
                    return newTask
                }

                let result = await task.value
                taskQueue.sync {
                    if imageTasks[key] == task { imageTasks.removeValue(forKey: key) }
                }
                guard !task.isCancelled else { return nil }
                if let image = result {
                    cache.setObject(image, forKey: key as NSString)
                    return image
                }
            }
            return nil
        }

        /// Cancel any in-flight image loads for a given attachment (all versions)
        public func cancelImageLoads(for attachmentId: UUID) {
            taskQueue.sync {
                let prefix = attachmentId.uuidString + "_"
                for (key, task) in imageTasks where key.hasPrefix(prefix) {
                    task.cancel()
                    imageTasks.removeValue(forKey: key)
                }
            }
        }

        /// Clear the in-memory image cache
        public func clearImageCache() { cache.removeAllObjects() }

        private func cacheKey(for id: UUID, version: MediaVersion) -> String {
            let v = switch version { case .original: "orig"; case .thumbnail: "thumb"; case .optimized: "opt" }
            return "\(id.uuidString)_\(v)"
        }

        /// Locate a media file by ID using known naming schemes
        public func getMediaFilePath(for mediaId: UUID) -> URL? {
            // Only return canonical stored path; do not probe legacy names or locations
            guard let attachment = mediaAttachments[mediaId] else { return nil }
            let url = mediaDirectory.appendingPathComponent(attachment.originalFileName)
            return fileManager.fileExists(atPath: url.path) ? url : nil
        }

        /// Delete a media attachment and its files
        public func deleteAttachment(_ attachment: MediaAttachment) {
            if let originalURL = getMediaURL(for: attachment, version: .original) {
                try? fileManager.removeItem(at: originalURL)
            }
            if let thumbnailURL = getMediaURL(for: attachment, version: .thumbnail) {
                try? fileManager.removeItem(at: thumbnailURL)
            }
            if let optimizedURL = getMediaURL(for: attachment, version: .optimized) {
                try? fileManager.removeItem(at: optimizedURL)
            }
            mediaAttachments.removeValue(forKey: attachment.id)
            saveMediaAttachments()
        }

        // MARK: - Private Methods

        private func createThumbnail(from image: UIImage, maxSize: CGSize) async -> UIImage {
            let aspectRatio = image.size.width / image.size.height
            var targetSize = maxSize
            if aspectRatio > 1 {
                targetSize.height = targetSize.width / aspectRatio
            } else {
                targetSize.width = targetSize.height * aspectRatio
            }
            let renderer = UIGraphicsImageRenderer(size: targetSize)
            return renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: targetSize)) }
        }

        private func optimizeImage(_ image: UIImage, maxSize: CGSize) async -> UIImage {
            let currentSize = image.size
            if currentSize.width <= maxSize.width, currentSize.height <= maxSize.height { return image }
            let widthRatio = maxSize.width / currentSize.width
            let heightRatio = maxSize.height / currentSize.height
            let scaleFactor = min(widthRatio, heightRatio)
            let targetSize = CGSize(width: currentSize.width * scaleFactor, height: currentSize.height * scaleFactor)
            let renderer = UIGraphicsImageRenderer(size: targetSize)
            return renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: targetSize)) }
        }

        private func loadMediaAttachments() {
            let attachmentsURL = documentsDirectory.appendingPathComponent("mediaAttachments.json")
            guard let data = try? Data(contentsOf: attachmentsURL),
                  let attachments = try? JSONDecoder().decode([UUID: MediaAttachment].self, from: data) else { return }
            let validated = attachments.validatedValues { SchemaValidation.mediaAttachment($0) }
            if !validated.errors.isEmpty { MonoLogger.general.warning(validated.errors.joined(separator: "; ")) }
            mediaAttachments = validated.items
            if validated.items.count != attachments.count { saveMediaAttachments() }
        }

        private func persist(_ records: [UUID: MediaAttachment]) throws {
            let validated = records.validatedValues { SchemaValidation.mediaAttachment($0) }
            guard validated.items.count == records.count else { throw MediaError.saveError("Invalid media metadata") }
            let url = documentsDirectory.appendingPathComponent("mediaAttachments.json")
            try JSONEncoder().encode(validated.items).write(to: url, options: .atomic)
        }

        public func saveMediaAttachments() {
            do { try persist(mediaAttachments) }
            catch { lastError = .saveError(error.localizedDescription) }
        }

        /// Add or update a media attachment (for import/restore purposes)
        public func addMediaAttachment(_ attachment: MediaAttachment) {
            mediaAttachments[attachment.id] = attachment
            saveMediaAttachments()
        }

        // MARK: - IMediaService Conformance

        /// Process and store media data
        public func processAndStore(media: MediaAttachment, data: Data) async throws -> MediaAttachment {
            isProcessing = true
            defer { isProcessing = false }

            // Use existing filename if provided, otherwise generate new one
            let originalFileName: String
            if !media.originalFileName.isEmpty {
                originalFileName = media.originalFileName
            } else {
                let fileExtension = media.type == .image ? "jpg" : "mp4"
                originalFileName = "\(media.id.uuidString)_original.\(fileExtension)"
            }

            // Save original file
            let originalURL = mediaDirectory.appendingPathComponent(originalFileName)
            try data.write(to: originalURL)

            // Process based on type - create new attachment with correct filename
            var processedMedia = MediaAttachment(
                id: media.id,
                noteId: media.noteId,
                type: media.type,
                originalFileName: originalFileName,
                thumbnailFileName: media.thumbnailFileName,
                optimizedFileName: media.optimizedFileName,
                fileSize: media.fileSize,
                width: media.width,
                height: media.height,
                duration: media.duration,
                createdAt: media.createdAt,
                textOverlay: media.textOverlay,
                displayOrder: media.displayOrder,
                processingStatus: media.processingStatus,
                localPath: media.localPath
            )

            if media.type == .image {
                // Create thumbnail and optimized version for images
                if let image = UIImage(data: data) {
                    // Create thumbnail
                    let thumbnail = await createThumbnail(from: image, maxSize: CGSize(width: 200, height: 200))
                    if let thumbnailData = thumbnail.jpegData(compressionQuality: 0.8) {
                        let thumbnailFileName = processedMedia.thumbnailFileName ?? "\(media.id.uuidString)_thumb.jpg"
                        let thumbnailURL = thumbnailDirectory.appendingPathComponent(thumbnailFileName)
                        try thumbnailData.write(to: thumbnailURL)
                        processedMedia.thumbnailFileName = thumbnailFileName
                    }

                    // Create optimized version
                    let optimized = await optimizeImage(image, maxSize: CGSize(width: 1920, height: 1920))
                    if let optimizedData = optimized.jpegData(compressionQuality: 0.9) {
                        let optimizedFileName = processedMedia.optimizedFileName ?? "\(media.id.uuidString)_optimized.jpg"
                        let optimizedURL = optimizedDirectory.appendingPathComponent(optimizedFileName)
                        try optimizedData.write(to: optimizedURL)
                        processedMedia.optimizedFileName = optimizedFileName
                    }
                }
            }

            // Update processing status
            processedMedia.processingStatus = .completed

            // Store in memory and persist
            mediaAttachments[media.id] = processedMedia
            saveMediaAttachments()

            return processedMedia
        }

        /// Delete media and its associated files
        public func deleteMedia(_ media: MediaAttachment) async throws {
            deleteAttachment(media)
        }
    }
#endif
