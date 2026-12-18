#if !EXTENSION
import Foundation

/// Queue data is a hint to accelerate synchronization. The durable note book
/// is compared to the last verified checkpoint even after a missing queue.
@MainActor
public final class QueuePersistence {
    private let key = "com.mono.github.sync.queue"
    private let defaults: UserDefaults

    public init(userDefaults: UserDefaults = .standard) {
        defaults = userDefaults
    }

    func loadQueue() -> [SyncQueueItem] {
        guard let bytes = defaults.data(forKey: key) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([SyncQueueItem].self, from: bytes)) ?? []
    }

    func saveQueue(_ items: [SyncQueueItem]) {
        guard !items.isEmpty else {
            defaults.removeObject(forKey: key)
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let bytes = try? encoder.encode(items) { defaults.set(bytes, forKey: key) }
    }
}
#endif
