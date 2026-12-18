import TeumCore
import Foundation

#if canImport(UIKit)
    import UIKit

    /// Two-level media cache service with memory and disk caching
    public final class MediaCacheService {
        public static let shared = MediaCacheService()

        // MARK: - Properties

        private let memoryCache = NSCache<NSString, CachedMedia>()
        private let diskCacheURL: URL
        private let processingQueue = DispatchQueue(label: "com.mono.mediacache", attributes: .concurrent)
        private let ioQueue = DispatchQueue(label: "com.mono.mediacache.io", qos: .background)

        // Cache configuration
        private let maxMemoryCacheSize = 100 * 1024 * 1024 // 100MB
        private let maxDiskCacheSize = 500 * 1024 * 1024 // 500MB
        private let maxCacheAge: TimeInterval = 7 * 24 * 60 * 60 // 7 days

        // Preloading configuration
        private let thumbnailPreloadRadius = 5 // Preload 5 items before and after
        private let fullImagePreloadRadius = 1 // Preload 1 item before and after

        // MARK: - Initialization

        public init() {
            // Setup memory cache
            memoryCache.totalCostLimit = maxMemoryCacheSize
            memoryCache.countLimit = 100

            // Setup disk cache directory
            let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            diskCacheURL = cacheDir.appendingPathComponent("MediaCache", isDirectory: true)

            // Create cache directory if needed
            try? FileManager.default.createDirectory(at: diskCacheURL, withIntermediateDirectories: true)

            // Setup memory warning observer
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleMemoryWarning),
                name: UIApplication.didReceiveMemoryWarningNotification,
                object: nil
            )

            // Start periodic cleanup
            startPeriodicCleanup()
        }

        // MARK: - Public Methods

        /// Get cached thumbnail
        public func getThumbnail(for mediaId: String, completion: @escaping (UIImage?) -> Void) {
            let key = thumbnailKey(for: mediaId)

            // Check memory cache
            if let cached = memoryCache.object(forKey: key as NSString) {
                completion(cached.image)
                return
            }

            // Check disk cache
            processingQueue.async { [weak self] in
                guard let self else { return }

                if let image = loadFromDisk(key: key) {
                    // Store in memory cache
                    let cached = CachedMedia(image: image, type: .thumbnail)
                    memoryCache.setObject(cached, forKey: key as NSString, cost: image.pngData()?.count ?? 0)

                    DispatchQueue.main.async {
                        completion(image)
                    }
                } else {
                    DispatchQueue.main.async {
                        completion(nil)
                    }
                }
            }
        }

        /// Cache thumbnail
        public func cacheThumbnail(_ image: UIImage, for mediaId: String) {
            let key = thumbnailKey(for: mediaId)
            let cached = CachedMedia(image: image, type: .thumbnail)

            // Store in memory cache
            memoryCache.setObject(cached, forKey: key as NSString, cost: image.pngData()?.count ?? 0)

            // Store in disk cache asynchronously
            ioQueue.async { [weak self] in
                self?.saveToDisk(image: image, key: key)
            }
        }

        /// Get cached full image
        public func getFullImage(for mediaId: String, completion: @escaping (UIImage?) -> Void) {
            let key = fullImageKey(for: mediaId)

            // Check memory cache
            if let cached = memoryCache.object(forKey: key as NSString) {
                completion(cached.image)
                return
            }

            // Check disk cache
            processingQueue.async { [weak self] in
                guard let self else { return }

                if let image = loadFromDisk(key: key) {
                    // Store in memory cache with higher cost
                    let cached = CachedMedia(image: image, type: .fullImage)
                    memoryCache.setObject(cached, forKey: key as NSString, cost: image.pngData()?.count ?? 0)

                    DispatchQueue.main.async {
                        completion(image)
                    }
                } else {
                    DispatchQueue.main.async {
                        completion(nil)
                    }
                }
            }
        }

        /// Cache full image
        public func cacheFullImage(_ image: UIImage, for mediaId: String) {
            let key = fullImageKey(for: mediaId)
            let cached = CachedMedia(image: image, type: .fullImage)

            // Store in memory cache
            memoryCache.setObject(cached, forKey: key as NSString, cost: image.pngData()?.count ?? 0)

            // Store in disk cache asynchronously
            ioQueue.async { [weak self] in
                self?.saveToDisk(image: image, key: key)
            }
        }

        /// Preload thumbnails for visible range
        public func preloadThumbnails(for mediaIds: [String], centerIndex: Int) {
            let startIndex = max(0, centerIndex - thumbnailPreloadRadius)
            let endIndex = min(mediaIds.count - 1, centerIndex + thumbnailPreloadRadius)

            processingQueue.async { [weak self] in
                for index in startIndex ... endIndex {
                    let mediaId = mediaIds[index]
                    let key = self?.thumbnailKey(for: mediaId) ?? ""

                    // Check if already cached
                    if self?.memoryCache.object(forKey: key as NSString) == nil {
                        // Load from disk if available
                        if let image = self?.loadFromDisk(key: key) {
                            let cached = CachedMedia(image: image, type: .thumbnail)
                            self?.memoryCache.setObject(cached, forKey: key as NSString, cost: image.pngData()?.count ?? 0)
                        }
                    }
                }
            }
        }

        /// Preload full images for gallery view
        public func preloadFullImages(for mediaIds: [String], centerIndex: Int) {
            let startIndex = max(0, centerIndex - fullImagePreloadRadius)
            let endIndex = min(mediaIds.count - 1, centerIndex + fullImagePreloadRadius)

            processingQueue.async { [weak self] in
                for index in startIndex ... endIndex {
                    let mediaId = mediaIds[index]
                    let key = self?.fullImageKey(for: mediaId) ?? ""

                    // Check if already cached
                    if self?.memoryCache.object(forKey: key as NSString) == nil {
                        // Load from disk if available
                        if let image = self?.loadFromDisk(key: key) {
                            let cached = CachedMedia(image: image, type: .fullImage)
                            self?.memoryCache.setObject(cached, forKey: key as NSString, cost: image.pngData()?.count ?? 0)
                        }
                    }
                }
            }
        }

        /// Clear all caches
        public func clearCache() {
            memoryCache.removeAllObjects()

            ioQueue.async { [weak self] in
                guard let self else { return }
                try? FileManager.default.removeItem(at: diskCacheURL)
                try? FileManager.default.createDirectory(at: diskCacheURL, withIntermediateDirectories: true)
            }
        }

        /// Clear memory cache only
        public func clearMemoryCache() {
            memoryCache.removeAllObjects()
        }

        /// Remove specific media from cache
        public func removeFromCache(mediaId: String) {
            let thumbnailKey = thumbnailKey(for: mediaId)
            let fullImageKey = fullImageKey(for: mediaId)

            memoryCache.removeObject(forKey: thumbnailKey as NSString)
            memoryCache.removeObject(forKey: fullImageKey as NSString)

            ioQueue.async { [weak self] in
                self?.removeFromDisk(key: thumbnailKey)
                self?.removeFromDisk(key: fullImageKey)
            }
        }

        // MARK: - Private Methods

        private func thumbnailKey(for mediaId: String) -> String {
            "thumb_\(mediaId)"
        }

        private func fullImageKey(for mediaId: String) -> String {
            "full_\(mediaId)"
        }

        private func diskCachePath(for key: String) -> URL {
            diskCacheURL.appendingPathComponent("\(key).jpg")
        }

        private func saveToDisk(image: UIImage, key: String) {
            let path = diskCachePath(for: key)

            // Compress image based on type
            let compressionQuality: CGFloat = key.hasPrefix("thumb_") ? 0.6 : 0.8

            if let data = image.jpegData(compressionQuality: compressionQuality) {
                try? data.write(to: path)
            }
        }

        private func loadFromDisk(key: String) -> UIImage? {
            let path = diskCachePath(for: key)

            guard FileManager.default.fileExists(atPath: path.path) else {
                return nil
            }

            // Check if file is too old
            if let attributes = try? FileManager.default.attributesOfItem(atPath: path.path),
               let modificationDate = attributes[.modificationDate] as? Date,
               Date().timeIntervalSince(modificationDate) > maxCacheAge
            {
                try? FileManager.default.removeItem(at: path)
                return nil
            }

            return UIImage(contentsOfFile: path.path)
        }

        private func removeFromDisk(key: String) {
            let path = diskCachePath(for: key)
            try? FileManager.default.removeItem(at: path)
        }

        @objc private func handleMemoryWarning() {
            // Clear memory cache on memory warning
            clearMemoryCache()
        }

        private func startPeriodicCleanup() {
            // Run cleanup every hour
            Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
                self?.performDiskCleanup()
            }
        }

        private func performDiskCleanup() {
            ioQueue.async { [weak self] in
                guard let self else { return }

                do {
                    let files = try FileManager.default.contentsOfDirectory(
                        at: diskCacheURL,
                        includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]
                    )

                    var totalSize: Int64 = 0
                    var fileInfos: [(url: URL, date: Date, size: Int64)] = []

                    for file in files {
                        let attributes = try file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                        if let date = attributes.contentModificationDate,
                           let size = attributes.fileSize
                        {
                            // Remove old files
                            if Date().timeIntervalSince(date) > maxCacheAge {
                                try? FileManager.default.removeItem(at: file)
                            } else {
                                totalSize += Int64(size)
                                fileInfos.append((file, date, Int64(size)))
                            }
                        }
                    }

                    // If cache is too large, remove oldest files (LRU)
                    if totalSize > maxDiskCacheSize {
                        // Sort by modification date (oldest first)
                        fileInfos.sort { $0.date < $1.date }

                        var currentSize = totalSize
                        for fileInfo in fileInfos {
                            if currentSize <= Int64(maxDiskCacheSize * 3 / 4) { // Keep 75% of max size
                                break
                            }

                            try? FileManager.default.removeItem(at: fileInfo.url)
                            currentSize -= fileInfo.size
                        }
                    }
                } catch {
                    // Ignore cleanup errors
                }
            }
        }
    }

    // MARK: - CachedMedia

    private class CachedMedia {
        enum MediaType {
            case thumbnail
            case fullImage
        }

        let image: UIImage
        let type: MediaType
        let cachedAt: Date

        init(image: UIImage, type: MediaType) {
            self.image = image
            self.type = type
            cachedAt = Date()
        }
    }

    // MARK: - Performance Optimization Extensions

    public extension MediaCacheService {
        /// Generate optimized thumbnail (square, center-cropped, aspect-fill)
        func generateOptimizedThumbnail(from image: UIImage,
                                        targetSize: CGSize = CGSize(width: 150, height: 150)) -> UIImage?
        {
            let renderer = UIGraphicsImageRenderer(size: targetSize)
            return renderer.image { _ in
                let sourceSize = image.size
                guard sourceSize.width > 0, sourceSize.height > 0 else { return }

                // Scale to fill, then center-crop to the target square
                let scale = max(targetSize.width / sourceSize.width,
                                targetSize.height / sourceSize.height)
                let scaledSize = CGSize(width: sourceSize.width * scale,
                                        height: sourceSize.height * scale)
                let origin = CGPoint(x: (targetSize.width - scaledSize.width) / 2,
                                     y: (targetSize.height - scaledSize.height) / 2)
                image.draw(in: CGRect(origin: origin, size: scaledSize))
            }
        }

        /// Load image with memory optimization
        func loadOptimizedImage(from url: URL, maxDimension: CGFloat = 1024) -> UIImage? {
            guard let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                return nil
            }

            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxDimension,
                kCGImageSourceCreateThumbnailWithTransform: true,
            ]

            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, options as CFDictionary) else {
                return nil
            }

            return UIImage(cgImage: cgImage)
        }
    }

#endif // canImport(UIKit)
