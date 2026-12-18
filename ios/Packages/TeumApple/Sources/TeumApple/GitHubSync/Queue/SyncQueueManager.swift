#if !EXTENSION
import Combine
import Foundation

/// One dirty entry per UUID. Enqueue and acknowledgement are serialized with
/// DayNoteManager edits. A save during a request gets a fresh entry ID even if
/// the number of pending notes does not change.
@MainActor
public final class SyncQueueManager: ObservableObject {
    @Published public private(set) var queueCount: Int
    private var dirty: [UUID: SyncQueueItem]
    private let persistence: QueuePersistence

    public init(persistence: QueuePersistence? = nil) {
        let persistence = persistence ?? QueuePersistence()
        self.persistence = persistence
        let items = persistence.loadQueue()
        dirty = Dictionary(items.map { ($0.noteId, $0) }, uniquingKeysWith: { a, b in
            a.timestamp > b.timestamp ? a : b
        })
        queueCount = dirty.count
        // Rewrite the old queue once to drop duplicated, plaintext note payloads.
        persistence.saveQueue(Array(dirty.values))
    }

    public func enqueue(_ item: SyncQueueItem) {
        enqueueBatch([item])
    }

    public func enqueueBatch(_ items: [SyncQueueItem]) {
        guard !items.isEmpty else { return }
        for item in items { dirty[item.noteId] = item }
        publish()
    }

    public func getAllItems() -> [SyncQueueItem] { Array(dirty.values) }

    public func removeItems(withIds ids: Set<UUID>) {
        let before = dirty.count
        dirty = dirty.filter { !ids.contains($0.value.id) }
        if before != dirty.count { publish() }
    }

    public func clearQueue() {
        dirty.removeAll()
        publish()
    }

    private func publish() {
        persistence.saveQueue(Array(dirty.values))
        queueCount = dirty.count
    }
}
#endif
