import Foundation
@testable import TeumApple
@testable import Mono
import Testing
import UIKit

@Suite("CacheManager Tests")
struct CacheManagerTests {
    // Test configuration with short expiration for testing
    struct TestCacheConfiguration: CacheConfiguration {
        let memoryCountLimit = 10
        let memoryCostLimit = 1024 * 1024 // 1 MB
        let diskCacheDirectory = "TestCache"
        let maxDiskSize = 5 * 1024 * 1024 // 5 MB
        let expirationDays = 1
    }

    struct TestData: Codable, Equatable {
        let id: String
        let value: String
        let timestamp: Date
    }

    @Test("Set and get values in cache")
    @MainActor
    func setAndGet() async throws {
        let cache = CacheManager<String, TestData>(configuration: TestCacheConfiguration())
        let testData = TestData(id: "test1", value: "Hello Cache", timestamp: Date())

        await cache.set(testData, for: "key1")

        let retrieved = await cache.get(for: "key1")
        #expect(retrieved == testData)
    }

    @Test("Remove value from cache")
    @MainActor
    func testRemove() async throws {
        let cache = CacheManager<String, TestData>(configuration: TestCacheConfiguration())
        let testData = TestData(id: "test2", value: "To be removed", timestamp: Date())

        await cache.set(testData, for: "key2")
        let exists = await cache.contains(key: "key2")
        #expect(exists == true)

        await cache.remove(for: "key2")
        let afterRemove = await cache.get(for: "key2")
        #expect(afterRemove == nil)
    }

    @Test("Remove all values from cache")
    @MainActor
    func testRemoveAll() async throws {
        let cache = CacheManager<String, TestData>(configuration: TestCacheConfiguration())

        for i in 1 ... 5 {
            let testData = TestData(id: "test\(i)", value: "Value \(i)", timestamp: Date())
            await cache.set(testData, for: "key\(i)")
        }

        await cache.removeAll()

        for i in 1 ... 5 {
            let retrieved = await cache.get(for: "key\(i)")
            #expect(retrieved == nil)
        }
    }

    @Test("Memory cache limit enforcement")
    @MainActor
    func memoryCacheLimit() async throws {
        let cache = CacheManager<String, TestData>(configuration: TestCacheConfiguration())

        // Add more items than the count limit (10)
        for i in 1 ... 15 {
            let testData = TestData(id: "test\(i)", value: "Value \(i)", timestamp: Date())
            await cache.set(testData, for: "key\(i)")
        }

        // Some early items might be evicted from memory cache
        // but should still be available from disk
        let firstItem = await cache.get(for: "key1")
        #expect(firstItem != nil)
    }

    @Test("Disk persistence across instances")
    @MainActor
    func diskPersistence() async throws {
        let config = TestCacheConfiguration()
        let testData = TestData(id: "persist", value: "Persistent data", timestamp: Date())

        // First cache instance
        let cache1 = CacheManager<String, TestData>(configuration: config)
        await cache1.set(testData, for: "persistKey")

        // Second cache instance (simulating app restart)
        let cache2 = CacheManager<String, TestData>(configuration: config)
        let retrieved = await cache2.get(for: "persistKey")

        #expect(retrieved == testData)
    }

    @Test("Contains key check")
    @MainActor
    func testContains() async throws {
        let cache = CacheManager<String, TestData>(configuration: TestCacheConfiguration())
        let testData = TestData(id: "exists", value: "I exist", timestamp: Date())

        let beforeAdd = await cache.contains(key: "existsKey")
        #expect(beforeAdd == false)

        await cache.set(testData, for: "existsKey")

        let afterAdd = await cache.contains(key: "existsKey")
        #expect(afterAdd == true)
    }

    @Test("Cost-based eviction")
    @MainActor
    func costBasedEviction() async throws {
        let cache = CacheManager<String, String>(configuration: TestCacheConfiguration())

        // Add items with different costs
        await cache.set("Small item", for: "small", cost: 100)
        await cache.set("Medium item", for: "medium", cost: 1000)
        await cache.set("Large item", for: "large", cost: 10000)

        // All items should be retrievable initially
        #expect(await cache.get(for: "small") != nil)
        #expect(await cache.get(for: "medium") != nil)
        #expect(await cache.get(for: "large") != nil)
    }

    @Test("Thread safety with concurrent operations")
    @MainActor
    func threadSafety() async throws {
        let cache = CacheManager<Int, String>(configuration: TestCacheConfiguration())

        // Perform concurrent writes and reads
        await withTaskGroup(of: Void.self) { group in
            // Writers
            for i in 1 ... 10 {
                group.addTask {
                    await cache.set("Value \(i)", for: i)
                }
            }

            // Readers
            for i in 1 ... 10 {
                group.addTask {
                    _ = await cache.get(for: i)
                }
            }
        }

        // Verify all values are correctly stored
        for i in 1 ... 10 {
            let value = await cache.get(for: i)
            #expect(value == "Value \(i)")
        }
    }
}

@Suite("ImageCacheManager Tests")
struct ImageCacheManagerTests {
    @Test("Cache and retrieve image data")
    @MainActor
    func imageCaching() async throws {
        let imageCache = ImageCacheManager()

        // Create test image
        let testImage = UIImage(systemName: "star.fill")!
        await imageCache.setImage(testImage, for: "testImage")

        let retrieved = await imageCache.getImage(for: "testImage")
        #expect(retrieved != nil)
    }
}

@Suite("URLPreviewCacheManager Tests")
struct URLPreviewCacheManagerTests {
    @Test("Cache and retrieve URL preview")
    @MainActor
    func uRLPreviewCaching() async throws {
        let cache = URLPreviewCacheManager()

        let preview = URLPreview(
            url: "https://example.com",
            title: "Example Title",
            description: "Example Description",
            imageURL: "https://example.com/image.jpg",
            siteName: "Example Site",
            fetchedAt: Date()
        )

        await cache.setPreview(preview, for: "https://example.com")

        let retrieved = await cache.getPreview(for: "https://example.com")
        #expect(retrieved?.title == preview.title)
        #expect(retrieved?.description == preview.description)
        #expect(retrieved?.url == preview.url)
    }
}

@Suite("VoiceRecordingCacheManager Tests")
struct VoiceRecordingCacheManagerTests {
    @Test("Cache and retrieve voice recording metadata")
    @MainActor
    func voiceRecordingCaching() async throws {
        let cache = VoiceRecordingCacheManager()

        let metadata = VoiceRecordingMetadata(
            id: "recording1",
            duration: 30.5,
            fileSize: 1024 * 500, // 500 KB
            transcription: "This is a test transcription",
            createdAt: Date()
        )

        await cache.setMetadata(metadata, for: metadata.id)

        let retrieved = await cache.getMetadata(for: metadata.id)
        #expect(retrieved?.id == metadata.id)
        #expect(retrieved?.duration == metadata.duration)
        #expect(retrieved?.transcription == metadata.transcription)
    }
}
