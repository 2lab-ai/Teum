@testable import TeumApple
import XCTest

private struct TestCacheConfig: CacheConfiguration {
    let memoryCountLimit = 10
    let memoryCostLimit = 1024 * 1024
    let diskCacheDirectory = "CacheManagerTests_\(UUID().uuidString)"
    let maxDiskSize = 5 * 1024 * 1024
    let expirationDays = 0 // expire immediately for expiry test
}

final class CacheManagerTests: XCTestCase {
    func testSetGetRemove() async {
        let cache = CacheManager<String, String>(configuration: TestCacheConfig())
        await cache.set("value", for: "key")
        let value = await cache.get(for: "key")
        XCTAssertEqual(value, "value")
        await cache.remove(for: "key")
        let removedValue = await cache.get(for: "key")
        XCTAssertNil(removedValue)
    }

    func testExpiration() async {
        let cache = CacheManager<String, String>(configuration: TestCacheConfig())
        await cache.set("value", for: "k")
        // Because expirationDays == 0, entries are expired immediately when reloaded from disk
        // Force removal from memory by removing all
        await cache.removeAll()
        let value = await cache.get(for: "k")
        XCTAssertNil(value)
    }
}
