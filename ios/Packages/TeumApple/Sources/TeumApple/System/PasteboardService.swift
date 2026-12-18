//
//  PasteboardService.swift
//  TeumApple

import TeumCore
import Foundation
import UniformTypeIdentifiers

#if canImport(UIKit)
    import UIKit

    /// Service for handling clipboard/pasteboard operations for media
    public class PasteboardService {
        private let pasteboard: UIPasteboard

        public init(pasteboard: UIPasteboard = .general) {
            self.pasteboard = pasteboard
        }

        // MARK: - Media Detection

        /// Check if pasteboard contains any supported media
        public func hasMedia() -> Bool {
            hasImages() || hasVideos()
        }

        /// Check if pasteboard contains images
        public func hasImages() -> Bool {
            // Include common concrete image types in addition to the generic public.image
            var types: [String] = [UTType.image.identifier,
                                   UTType.png.identifier,
                                   UTType.jpeg.identifier,
                                   UTType.gif.identifier]
            if #available(iOS 14.0, *) {
                types.append(UTType.heic.identifier)
                types.append(UTType.heif.identifier)
                types.append(UTType.webP.identifier)
            }

            return pasteboard.hasImages || pasteboard.contains(pasteboardTypes: types)
        }

        /// Check if pasteboard contains videos
        public func hasVideos() -> Bool {
            pasteboard.contains(pasteboardTypes: [
                UTType.movie.identifier,
                UTType.video.identifier,
                UTType.mpeg4Movie.identifier,
                UTType.quickTimeMovie.identifier,
            ])
        }

        // MARK: - Media Extraction

        /// Extract all media from pasteboard
        public func extractMedia() -> [(data: Data, type: MediaAttachment.MediaType, fileName: String?)] {
            var mediaItems: [(Data, MediaAttachment.MediaType, String?)] = []

            // Extract images
            let images = extractImages()
            mediaItems.append(contentsOf: images)

            // Extract videos
            let videos = extractVideos()
            mediaItems.append(contentsOf: videos)

            return mediaItems
        }

        /// Extract images from pasteboard
        public func extractImages() -> [(data: Data, type: MediaAttachment.MediaType, fileName: String?)] {
            var images: [(Data, MediaAttachment.MediaType, String?)] = []

            // Try to get images directly
            if let pasteboardImages = pasteboard.images {
                for (index, image) in pasteboardImages.prefix(10).enumerated() {
                    if let data = image.jpegData(compressionQuality: 0.9) {
                        let fileName = "pasted_image_\(index + 1).jpg"
                        images.append((data, .image, fileName))
                    }
                }
            }

            // Try to get image data from items
            if images.isEmpty {
                for item in pasteboard.items.prefix(10) {
                    // Check for image data
                    if let imageData = item[UTType.image.identifier] as? Data {
                        let fileName = generateFileName(for: .image)
                        images.append((imageData, .image, fileName))
                    } else if let pngData = item[UTType.png.identifier] as? Data {
                        let fileName = generateFileName(for: .image, extension: "png")
                        images.append((pngData, .image, fileName))
                    } else if let jpegData = item[UTType.jpeg.identifier] as? Data {
                        let fileName = generateFileName(for: .image, extension: "jpg")
                        images.append((jpegData, .image, fileName))
                    } else if let gifData = item[UTType.gif.identifier] as? Data {
                        // Convert GIF to static image for now
                        if let image = UIImage(data: gifData),
                           let jpegData = image.jpegData(compressionQuality: 0.9)
                        {
                            let fileName = generateFileName(for: .image, extension: "jpg")
                            images.append((jpegData, .image, fileName))
                        }
                    } else if let heicData = item[UTType.heic.identifier] as? Data {
                        // Convert HEIC to JPEG for compatibility with downstream pipelines
                        if let image = UIImage(data: heicData),
                           let jpegData = image.jpegData(compressionQuality: 0.9)
                        {
                            let fileName = generateFileName(for: .image, extension: "jpg")
                            images.append((jpegData, .image, fileName))
                        }
                    } else if let heifData = item[UTType.heif.identifier] as? Data {
                        if let image = UIImage(data: heifData),
                           let jpegData = image.jpegData(compressionQuality: 0.9)
                        {
                            let fileName = generateFileName(for: .image, extension: "jpg")
                            images.append((jpegData, .image, fileName))
                        }
                    } else if let webpData = item[UTType.webP.identifier] as? Data {
                        // Try to decode WEBP to UIImage if supported (iOS 16+). If not, pass through data.
                        if let image = UIImage(data: webpData),
                           let jpegData = image.jpegData(compressionQuality: 0.9)
                        {
                            let fileName = generateFileName(for: .image, extension: "jpg")
                            images.append((jpegData, .image, fileName))
                        } else {
                            let fileName = generateFileName(for: .image, extension: "webp")
                            images.append((webpData, .image, fileName))
                        }
                    }
                }
            }

            return images
        }

        /// Extract videos from pasteboard
        public func extractVideos() -> [(data: Data, type: MediaAttachment.MediaType, fileName: String?)] {
            var videos: [(Data, MediaAttachment.MediaType, String?)] = []

            for item in pasteboard.items.prefix(10) {
                // Check for video data with various UTTypes
                let videoTypes = [
                    UTType.movie.identifier,
                    UTType.video.identifier,
                    UTType.mpeg4Movie.identifier,
                    UTType.quickTimeMovie.identifier,
                ]

                for videoType in videoTypes {
                    if let videoData = item[videoType] as? Data {
                        let fileExt = fileExtension(for: videoType)
                        let fileName = generateFileName(for: .video, extension: fileExt)
                        videos.append((videoData, .video, fileName))
                        break // Found video in this item, move to next
                    }
                }
            }

            return videos
        }

        // MARK: - Paste Operations

        /// Paste single image to pasteboard
        public func pasteImage(_ image: UIImage) {
            pasteboard.image = image
        }

        /// Paste multiple images to pasteboard
        public func pasteImages(_ images: [UIImage]) {
            pasteboard.images = images
        }

        /// Paste media data to pasteboard
        public func pasteMediaData(_ data: Data, type: MediaAttachment.MediaType) {
            switch type {
            case .image:
                if let image = UIImage(data: data) {
                    pasteboard.image = image
                }
            case .video:
                pasteboard.setData(data, forPasteboardType: UTType.movie.identifier)
            }
        }

        // MARK: - Cleanup

        /// Clear pasteboard after successful paste
        public func clearAfterPaste() {
            // Only clear if we just pasted media
            if hasMedia() {
                // Store current change count
                let changeCount = pasteboard.changeCount

                // Clear the pasteboard
                pasteboard.items = []

                // Log the operation
                MonoLogger.general.info("Cleared pasteboard after paste (change count: \(changeCount))")
            }
        }

        /// Clear specific types from pasteboard
        public func clearMediaTypes() {
            var remainingItems: [[String: Any]] = []

            // Filter out media types
            for item in pasteboard.items {
                var filteredItem: [String: Any] = [:]

                for (key, value) in item where !isMediaType(key) {
                    // Keep non-media types
                    filteredItem[key] = value
                }

                if !filteredItem.isEmpty {
                    remainingItems.append(filteredItem)
                }
            }

            pasteboard.items = remainingItems
        }

        // MARK: - Private Helpers

        private func generateFileName(
            for type: MediaAttachment.MediaType,
            extension ext: String? = nil
        ) -> String {
            let timestamp = Int(Date().timeIntervalSince1970)
            let defaultExt = type == .image ? "jpg" : "mp4"
            let fileExt = ext ?? defaultExt
            return "pasted_\(type.rawValue)_\(timestamp).\(fileExt)"
        }

        private func fileExtension(for typeIdentifier: String) -> String {
            switch typeIdentifier {
            case UTType.png.identifier:
                "png"
            case UTType.jpeg.identifier:
                "jpg"
            case UTType.gif.identifier:
                "gif"
            case UTType.heic.identifier:
                "heic"
            case UTType.heif.identifier:
                "heif"
            case UTType.webP.identifier:
                "webp"
            case UTType.mpeg4Movie.identifier:
                "mp4"
            case UTType.quickTimeMovie.identifier:
                "mov"
            default:
                "mp4"
            }
        }

        private func isMediaType(_ typeIdentifier: String) -> Bool {
            let mediaTypes = [
                UTType.image.identifier,
                UTType.png.identifier,
                UTType.jpeg.identifier,
                UTType.gif.identifier,
                UTType.heic.identifier,
                UTType.heif.identifier,
                UTType.webP.identifier,
                UTType.movie.identifier,
                UTType.video.identifier,
                UTType.mpeg4Movie.identifier,
                UTType.quickTimeMovie.identifier,
            ]
            return mediaTypes.contains(typeIdentifier)
        }
    }

    // MARK: - Pasteboard Monitoring

    /// Extension for monitoring pasteboard changes
    public extension PasteboardService {
        /// Monitor pasteboard for media changes
        func startMonitoring(onMediaDetected: @escaping () -> Void) -> PasteboardMonitor {
            PasteboardMonitor(
                pasteboard: pasteboard,
                onMediaDetected: onMediaDetected
            )
        }
    }

    /// Monitor for pasteboard changes
    public class PasteboardMonitor {
        private let pasteboard: UIPasteboard
        private let onMediaDetected: () -> Void
        private var timer: Timer?
        private var lastChangeCount: Int

        init(pasteboard: UIPasteboard, onMediaDetected: @escaping () -> Void) {
            self.pasteboard = pasteboard
            self.onMediaDetected = onMediaDetected
            lastChangeCount = pasteboard.changeCount
            startMonitoring()
        }

        private func startMonitoring() {
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                self?.checkForChanges()
            }
        }

        private func checkForChanges() {
            let currentChangeCount = pasteboard.changeCount

            if currentChangeCount != lastChangeCount {
                lastChangeCount = currentChangeCount

                // Check if new content has media
                let service = PasteboardService(pasteboard: pasteboard)
                if service.hasMedia() {
                    onMediaDetected()
                }
            }
        }

        public func stop() {
            timer?.invalidate()
            timer = nil
        }

        deinit {
            stop()
        }
    }

#endif // canImport(UIKit)
