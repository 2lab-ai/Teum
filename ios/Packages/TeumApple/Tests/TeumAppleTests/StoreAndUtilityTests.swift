import Foundation
@testable import TeumApple
import TeumCore
import Testing

/// The note store, event publisher, cache and validators in TeumApple.
@Suite("TeumApple stores and utilities")
struct StoreAndUtilityTests {
    // MARK: - Repository Tests

    @Test("NoteStore: round trip, and unreadable data is an error, never an empty list")
    func noteStore() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = NoteStore(defaults: defaults)
        #expect(try store.load().notes.isEmpty)

        let note = DayNote(date: Date(), text: "Test note")
        try await store.save(note)
        #expect(try store.load().notes == [note])
        #expect(try await store.getNote(by: note.id) == note)

        // Corrupt data: load throws and the bytes on disk stay as they were.
        let garbage = Data("not json".utf8)
        defaults.set(garbage, forKey: SharedDataKey.dayNotes)
        #expect(throws: StoreError.self) { try store.load() }
        #expect(throws: StoreError.self) { try store.update { $0.save(DayNote(text: "x")) } }
        #expect(defaults.data(forKey: SharedDataKey.dayNotes) == garbage)
    }

    @Test("DDayStore: round trip, and unreadable data is an error, never an empty list")
    func ddayStore() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = DDayStore(defaults: defaults)
        #expect(try store.load().isEmpty)

        let trip = DDay(title: "Trip", date: Date(timeIntervalSince1970: 1_800_000_000), color: HexColor("#FF8800"))
        try store.save([trip])
        #expect(try store.load() == [trip])

        let garbage = Data("not json".utf8)
        defaults.set(garbage, forKey: SharedDataKey.ddays)
        #expect(throws: StoreError.self) { try store.load() }
        #expect(defaults.data(forKey: SharedDataKey.ddays) == garbage)
    }

    // Security (backup key, envelope, seed) is tested in Packages/TeumCore against contract/vectors/backup.json.

    // MARK: - Event Publisher Tests

    @Test("InMemoryEventPublisher Basic Operations")
    func inMemoryEventPublisher() async throws {
        let publisher = InMemoryEventPublisher()

        // Each event is delivered on its own Task, so appends race: guard them with a lock.
        let lock = NSLock()
        var events: [DomainEvent] = []
        var receivedEvents: [DomainEvent] { lock.withLock { events } }

        // Subscribe to events
        let subscriptionId = publisher.subscribe { (event: DomainEvent) in
            lock.withLock { events.append(event) }
        }

        // Publish events
        let testNote = DayNote(date: Date(), text: "Test")
        await publisher.publish(.noteCreated(testNote))
        await publisher.publish(.noteUpdated(testNote))
        await publisher.publish(.noteDeleted(testNote.id))

        // Delivery is asynchronous: poll up to 2 s instead of a fixed 0.1 s sleep (flaky under load).
        for _ in 0 ..< 40 where receivedEvents.count < 3 {
            try await Task.sleep(nanoseconds: 50_000_000)
        }

        // Verify events were received
        #expect(receivedEvents.count >= 3, "Should have received at least 3 events")

        // Unsubscribe
        publisher.unsubscribe(subscriptionId)
    }

    // MARK: - Cache Manager Tests

    @Test("CacheManager Basic Operations")
    func cacheManagerBasicOps() async throws {
        struct TestConfig: CacheConfiguration {
            let memoryCountLimit = 100
            let memoryCostLimit = 1024 * 1024
            let diskCacheDirectory = "test_cache_\(UUID().uuidString)"
            let maxDiskSize = 10 * 1024 * 1024
            let expirationDays = 7
        }

        let cache = CacheManager<String, String>(configuration: TestConfig())

        // Test set and get
        await cache.set("value1", for: "key1")
        await cache.set("value2", for: "key2")

        let value1 = await cache.get(for: "key1")
        let value2 = await cache.get(for: "key2")

        #expect(value1 == "value1")
        #expect(value2 == "value2")

        // Test remove
        await cache.remove(for: "key1")
        let removedValue = await cache.get(for: "key1")
        #expect(removedValue == nil)

        // Test remove all
        await cache.removeAll()
        let clearedValue = await cache.get(for: "key2")
        #expect(clearedValue == nil)
    }

    // MARK: - Validation Tests

    @Test("Validators Basic Operations")
    func validators() async throws {
        // Test filename sanitization
        let unsafeFilenames = [
            "../../../etc/passwd",
            "file/with/slashes.txt",
            "file\\with\\backslashes.txt",
            "  whitespace  ",
            "",
        ]

        let expectedSanitized = [
            "etc_passwd",
            "file_with_slashes.txt",
            "file_with_backslashes.txt",
            "whitespace",
            "unknown",
        ]

        for (index, filename) in unsafeFilenames.enumerated() {
            let sanitized = Validators.sanitizeFileName(filename)
            #expect(sanitized == expectedSanitized[index],
                    "Filename \(filename) should be sanitized to \(expectedSanitized[index])")
        }

        // Test UUID validation
        let validUUIDs = [
            "550e8400-e29b-41d4-a716-446655440000",
            UUID().uuidString,
        ]

        let invalidUUIDs = [
            "not-a-uuid",
            "550e8400-e29b-41d4-a716",
            "",
            nil,
        ]

        for uuid in validUUIDs {
            #expect(Validators.isValidUUIDString(uuid), "\(uuid) should be a valid UUID")
        }

        for uuid in invalidUUIDs {
            #expect(!Validators.isValidUUIDString(uuid), "\(uuid ?? "nil") should be invalid")
        }
    }
}
