import Foundation
import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

public protocol CacheConfiguration {
    var memoryCountLimit: Int { get }
    var memoryCostLimit: Int { get }
    var diskCacheDirectory: String { get }
    var maxDiskSize: Int { get }
    var expirationDays: Int { get }
}

public struct DefaultCacheConfiguration: CacheConfiguration {
    public let memoryCountLimit = 100
    public let memoryCostLimit = 50 * 1024 * 1024 // 50 MB
    public let diskCacheDirectory = "CacheManager"
    public let maxDiskSize = 100 * 1024 * 1024 // 100 MB
    public let expirationDays = 7

    public init() {}
}

public actor CacheManager<Key: Hashable & Codable, Value: Codable>: ObservableObject {
    private let memoryCache = NSCache<WrappedKey, CacheEntry>()
    private let fileManager = FileManager.default
    private let configuration: CacheConfiguration

    private var diskCacheURL: URL {
        let paths = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)
        let cacheURL = paths[0].appendingPathComponent(configuration.diskCacheDirectory)
        try? fileManager.createDirectory(at: cacheURL, withIntermediateDirectories: true)
        return cacheURL
    }

    public init(configuration: CacheConfiguration = DefaultCacheConfiguration()) {
        self.configuration = configuration

        // Setup memory cache directly in init
        memoryCache.countLimit = configuration.memoryCountLimit
        memoryCache.totalCostLimit = configuration.memoryCostLimit

        // Schedule cleanup asynchronously
        Task {
            await cleanupExpiredCache()
        }
    }

    // Removed setupMemoryCache - logic moved to init

    // MARK: - Public Methods

    public func set(_ value: Value, for key: Key, cost: Int = 0) async {
        let expirationInterval = configuration.expirationDays > 0
            ? TimeInterval(configuration.expirationDays * 24 * 60 * 60)
            : TimeInterval(60) // For testing: 1 minute in memory, but will expire immediately when read from disk
        let entry = CacheEntry(value: value, expirationDate: Date().addingTimeInterval(expirationInterval))

        // Memory cache
        memoryCache.setObject(entry, forKey: WrappedKey(key), cost: cost)

        // Disk cache - for zero expiration days, save with past date so it expires when read from disk
        if configuration.expirationDays == 0 {
            // Past date for immediate disk expiry
            let diskEntry = CacheEntry(value: value, expirationDate: Date().addingTimeInterval(-1))
            saveToDiskEntry(diskEntry, for: key)
        } else {
            saveToDisk(entry, for: key)
        }
    }

    public func get(for key: Key) async -> Value? {
        // Check memory cache first
        if let entry = memoryCache.object(forKey: WrappedKey(key)) {
            if entry.expirationDate > Date() {
                return entry.value
            } else {
                memoryCache.removeObject(forKey: WrappedKey(key))
            }
        }

        // Check disk cache
        if let entry = loadFromDisk(for: key) {
            if entry.expirationDate > Date() {
                // Re-populate memory cache
                memoryCache.setObject(entry, forKey: WrappedKey(key))
                return entry.value
            } else {
                removeFromDisk(for: key)
                return nil
            }
        }

        return nil
    }

    public func remove(for key: Key) async {
        memoryCache.removeObject(forKey: WrappedKey(key))
        removeFromDisk(for: key)
    }

    public func removeAll() async {
        memoryCache.removeAllObjects()
        try? fileManager.removeItem(at: diskCacheURL)
        try? fileManager.createDirectory(at: diskCacheURL, withIntermediateDirectories: true)
    }

    public func contains(key: Key) async -> Bool {
        await get(for: key) != nil
    }

    // MARK: - Private Methods

    private func saveToDisk(_ entry: CacheEntry, for key: Key) {
        saveToDiskEntry(entry, for: key)
    }

    private func saveToDiskEntry(_ entry: CacheEntry, for key: Key) {
        let fileURL = diskCacheURL.appendingPathComponent(cacheFileName(for: key))

        do {
            let encoder = JSONEncoder()
            let data = try encoder.encode(entry)
            try data.write(to: fileURL)
        } catch {
            // Log error: Failed to save cache to disk
        }
    }

    private func loadFromDisk(for key: Key) -> CacheEntry? {
        let fileURL = diskCacheURL.appendingPathComponent(cacheFileName(for: key))

        guard fileManager.fileExists(atPath: fileURL.path) else {
            return nil
        }

        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            return try decoder.decode(CacheEntry.self, from: data)
        } catch {
            // Log error: Failed to load cache from disk
            return nil
        }
    }

    private func removeFromDisk(for key: Key) {
        let fileURL = diskCacheURL.appendingPathComponent(cacheFileName(for: key))
        try? fileManager.removeItem(at: fileURL)
    }

    private func cacheFileName(for key: Key) -> String {
        let keyData = try? JSONEncoder().encode(key)
        let keyString = keyData?.base64EncodedString() ?? ""
        return keyString.replacingOccurrences(of: "/", with: "_")
    }

    private func cleanupExpiredCache() {
        Task {
            guard let files = try? fileManager.contentsOfDirectory(
                at: diskCacheURL,
                includingPropertiesForKeys: [.creationDateKey]
            ) else {
                return
            }

            let expirationDate = Date().addingTimeInterval(-TimeInterval(configuration.expirationDays * 24 * 60 * 60))

            for fileURL in files {
                if let attributes = try? fileManager.attributesOfItem(atPath: fileURL.path),
                   let creationDate = attributes[.creationDate] as? Date,
                   creationDate < expirationDate
                {
                    try? fileManager.removeItem(at: fileURL)
                }
            }
        }
    }

    // MARK: - Helper Types

    private final class WrappedKey: NSObject {
        let key: Key

        init(_ key: Key) {
            self.key = key
        }

        override var hash: Int {
            key.hashValue
        }

        override func isEqual(_ object: Any?) -> Bool {
            guard let other = object as? WrappedKey else { return false }
            return key == other.key
        }
    }

    private final class CacheEntry: Codable, @unchecked Sendable {
        let value: Value
        let expirationDate: Date

        init(value: Value, expirationDate: Date) {
            self.value = value
            self.expirationDate = expirationDate
        }
    }
}

// MARK: - Specialized Cache Managers

actor ImageCacheManager {
    static let shared = ImageCacheManager()
    private let cache = CacheManager<String, Data>(configuration: ImageCacheConfiguration())

    init() {}

    #if canImport(UIKit)
        func setImage(_ image: UIImage, for key: String) async {
            guard let data = image.jpegData(compressionQuality: 0.8) else { return }
            await cache.set(data, for: key, cost: data.count)
        }

        func getImage(for key: String) async -> UIImage? {
            guard let data = await cache.get(for: key) else { return nil }
            return UIImage(data: data)
        }
    #endif

    func removeImage(for key: String) async {
        await cache.remove(for: key)
    }

    func removeAll() async {
        await cache.removeAll()
    }
}

struct ImageCacheConfiguration: CacheConfiguration {
    let memoryCountLimit = 50
    let memoryCostLimit = 100 * 1024 * 1024 // 100 MB
    let diskCacheDirectory = "ImageCache"
    let maxDiskSize = 200 * 1024 * 1024 // 200 MB
    let expirationDays = 30
}

// MARK: - URL Preview Cache

struct URLPreview: Codable {
    let url: String
    let title: String?
    let description: String?
    let imageURL: String?
    let siteName: String?
    let fetchedAt: Date
}

actor URLPreviewCacheManager {
    static let shared = URLPreviewCacheManager()
    private let cache = CacheManager<String, URLPreview>(configuration: URLPreviewCacheConfiguration())

    init() {}

    func setPreview(_ preview: URLPreview, for key: String) async {
        await cache.set(preview, for: key)
    }

    func getPreview(for key: String) async -> URLPreview? {
        await cache.get(for: key)
    }

    func removePreview(for key: String) async {
        await cache.remove(for: key)
    }

    func contains(key: String) async -> Bool {
        await cache.contains(key: key)
    }
}

struct URLPreviewCacheConfiguration: CacheConfiguration {
    let memoryCountLimit = 200
    let memoryCostLimit = 20 * 1024 * 1024 // 20 MB
    let diskCacheDirectory = "URLPreviewCache"
    let maxDiskSize = 50 * 1024 * 1024 // 50 MB
    let expirationDays = 14
}

// MARK: - Voice Recording Cache

struct VoiceRecordingMetadata: Codable {
    let id: String
    let duration: TimeInterval
    let fileSize: Int
    let transcription: String?
    let createdAt: Date
}

actor VoiceRecordingCacheManager {
    static let shared = VoiceRecordingCacheManager()
    private let cache = CacheManager<String, VoiceRecordingMetadata>(configuration: VoiceRecordingCacheConfiguration())

    init() {}

    func setMetadata(_ metadata: VoiceRecordingMetadata, for key: String) async {
        await cache.set(metadata, for: key)
    }

    func getMetadata(for key: String) async -> VoiceRecordingMetadata? {
        await cache.get(for: key)
    }

    func removeMetadata(for key: String) async {
        await cache.remove(for: key)
    }

    func removeAll() async {
        await cache.removeAll()
    }
}

struct VoiceRecordingCacheConfiguration: CacheConfiguration {
    let memoryCountLimit = 50
    let memoryCostLimit = 10 * 1024 * 1024 // 10 MB
    let diskCacheDirectory = "VoiceRecordingCache"
    let maxDiskSize = 100 * 1024 * 1024 // 100 MB
    let expirationDays = 30
}
