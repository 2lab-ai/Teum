#if os(iOS) && !EXTENSION
    import Combine
    import Foundation

    /// Manages the sync queue with thread-safe operations and deduplication
    public final class SyncQueueManager: ObservableObject {
        // MARK: - Published Properties

        @Published public private(set) var queueCount: Int = 0
        @Published public private(set) var isProcessing: Bool = false
        @Published public private(set) var lastError: Error?

        // MARK: - Private Properties

        private var queue: [SyncQueueItem] = []
        private let persistence: QueuePersistence
        private let queueLock = NSLock()
        private let processingLock = NSLock()
        private var cancellables = Set<AnyCancellable>()

        // Timer for periodic compaction
        private var compactionTimer: Timer?

        // MARK: - Initialization

        public init(persistence: QueuePersistence = QueuePersistence()) {
            self.persistence = persistence
            loadQueue()
            setupCompactionTimer()
        }

        deinit {
            compactionTimer?.invalidate()
        }

        // MARK: - Public Methods - Queue Operations

        /// Enqueue a new sync operation
        public func enqueue(_ item: SyncQueueItem) {
            queueLock.lock()
            defer {
                queueLock.unlock()
                updateQueueCount()
            }

            // Check for duplicates and perform deduplication
            let deduplicatedQueue = deduplicateWithNewItem(item)
            queue = deduplicatedQueue

            // Sort queue by priority and timestamp
            queue.sort()

            // Persist immediately for critical operations
            if item.priority == .urgent || item.operation == .delete {
                persistence.saveQueue(queue)
            }
            // Debug log
            MonoLogger.sync.debug("[Queue] Enqueued item note=\(item.noteId.uuidString.prefix(8)) op=\(item.operation.rawValue) prio=\(item.priority) depth=\(queue.filter { !$0.isDeduplicated && !$0.isProcessing }.count)")
        }

        /// Enqueue multiple items efficiently
        public func enqueueBatch(_ items: [SyncQueueItem]) {
            queueLock.lock()
            defer {
                queueLock.unlock()
                updateQueueCount()
            }

            // Add all items first
            queue.append(contentsOf: items)

            // Deduplicate the entire queue
            queue = deduplicateQueue(queue)

            // Sort by priority
            queue.sort()

            // Persist the updated queue
            persistence.saveQueue(queue)
            MonoLogger.sync.debug("[Queue] Enqueued batch count=\(items.count) depth=\(queue.filter { !$0.isDeduplicated && !$0.isProcessing }.count)")
        }

        /// Dequeue the next item for processing
        public func dequeue() -> SyncQueueItem? {
            queueLock.lock()
            defer {
                queueLock.unlock()
                updateQueueCount()
            }

            // Find the first item that's ready for processing and not already being processed
            guard let index = queue.firstIndex(where: { item in
                !item.isDeduplicated && !item.isProcessing && item.isReadyForRetry
            }) else {
                return nil
            }

            // Mark as processing before removing from queue
            var item = queue[index]
            item.isProcessing = true
            queue[index] = item

            // Persist the updated state to prevent race conditions
            persistence.saveQueue(queue)

            MonoLogger.sync.debug("[Queue] Dequeued item note=\(item.noteId.uuidString.prefix(8)) op=\(item.operation.rawValue) retries=\(item.retryCount) depth=\(queue.filter { !$0.isDeduplicated && !$0.isProcessing }.count)")
            return item
        }

        /// Peek at the next item without removing it
        public func peek() -> SyncQueueItem? {
            queueLock.lock()
            defer { queueLock.unlock() }

            return queue.first { item in
                !item.isDeduplicated && !item.isProcessing && item.isReadyForRetry
            }
        }

        /// Mark an item as completed (remove from queue)
        public func markCompleted(_ item: SyncQueueItem) {
            queueLock.lock()
            defer {
                queueLock.unlock()
                updateQueueCount()
            }

            // Find and remove the item from queue if it exists
            if let index = queue.firstIndex(where: { $0.id == item.id }) {
                var completedItem = queue[index]
                completedItem.isProcessing = false
                completedItem.hasBeenSynced = true

                // Remove the completed item from queue
                queue.remove(at: index)
            }

            // Persist the updated queue
            persistence.saveQueue(queue)

            // Clear error state if this was successful
            DispatchQueue.main.async {
                self.lastError = nil
            }
            MonoLogger.sync.debug("[Queue] Completed item note=\(item.noteId.uuidString.prefix(8)) op=\(item.operation.rawValue) depth=\(queue.filter { !$0.isDeduplicated && !$0.isProcessing }.count)")
        }

        /// Mark an item as failed and re-queue if retries remain
        public func markFailed(_ item: SyncQueueItem, error: Error) {
            queueLock.lock()
            defer {
                queueLock.unlock()
                updateQueueCount()
            }

            // Update error state
            DispatchQueue.main.async {
                self.lastError = error
            }

            // First, find and remove the processing item if it exists
            if let index = queue.firstIndex(where: { $0.id == item.id }) {
                queue.remove(at: index)
            }

            // Create updated item with retry info and clear processing flag
            var updatedItem = item.incrementRetry(withError: error.localizedDescription)
            updatedItem.isProcessing = false

            // Re-queue if retries remain
            if !updatedItem.hasExceededRetryLimit {
                queue.append(updatedItem)
                queue.sort()
            } else {
                // Keep failed items for debugging but mark as failed
                queue.append(updatedItem)
            }

            persistence.saveQueue(queue)
            MonoLogger.sync.warning("[Queue] Failed item note=\(item.noteId.uuidString.prefix(8)) op=\(item.operation.rawValue) retries=\(updatedItem.retryCount) depth=\(queue.filter { !$0.isDeduplicated && !$0.isProcessing }.count) error=\(error.localizedDescription)")
        }

        /// Get all items in the queue
        public func getAllItems() -> [SyncQueueItem] {
            queueLock.lock()
            defer { queueLock.unlock() }

            return queue.filter { !$0.isDeduplicated }
        }

        /// Get items by note ID
        public func getItems(forNoteId noteId: UUID) -> [SyncQueueItem] {
            queueLock.lock()
            defer { queueLock.unlock() }

            return queue.filter { $0.noteId == noteId && !$0.isDeduplicated }
        }

        /// Clear all items from the queue
        public func clearQueue() {
            queueLock.lock()
            defer {
                queueLock.unlock()
                updateQueueCount()
            }

            queue.removeAll()
            persistence.clearQueue()
        }

        /// Remove specific items from the queue
        public func removeItems(withIds ids: Set<UUID>) {
            queueLock.lock()
            defer {
                queueLock.unlock()
                updateQueueCount()
            }

            queue.removeAll { ids.contains($0.id) }
            persistence.saveQueue(queue)
        }

        /// Get queue statistics
        public func getStatistics() -> QueueStats {
            persistence.getQueueStats()
        }

        // MARK: - Private Methods

        private func loadQueue() {
            queueLock.lock()
            defer {
                queueLock.unlock()
                updateQueueCount()
            }

            queue = persistence.loadQueue()
            queue.sort()
        }

        private func updateQueueCount() {
            let activeCount = queue.filter {
                !$0.isDeduplicated &&
                    !$0.hasExceededRetryLimit &&
                    !$0.isProcessing // Don't count items currently being processed
            }.count
            DispatchQueue.main.async {
                self.queueCount = activeCount
            }
        }

        private func setupCompactionTimer() {
            // Run compaction every 5 minutes
            compactionTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
                self?.performCompaction()
            }
        }

        private func performCompaction() {
            queueLock.lock()
            defer {
                queueLock.unlock()
                updateQueueCount()
            }

            let compactedQueue = persistence.compactQueue(queue)
            if compactedQueue.count < queue.count {
                queue = compactedQueue
                persistence.saveQueue(queue)
            }
        }

        // MARK: - Deduplication Logic

        private func deduplicateWithNewItem(_ newItem: SyncQueueItem) -> [SyncQueueItem] {
            var deduplicatedQueue: [SyncQueueItem] = []

            for existingItem in queue {
                // Only deduplicate if the existing item has been successfully synced
                // This prevents data loss from unsynced changes
                if newItem.supersedes(existingItem), existingItem.hasBeenSynced {
                    let deduplicated = existingItem.asDeduplicated()
                    deduplicatedQueue.append(deduplicated)
                } else {
                    deduplicatedQueue.append(existingItem)
                }
            }

            // Add the new item
            deduplicatedQueue.append(newItem)

            return deduplicatedQueue
        }

        private func deduplicateQueue(_ items: [SyncQueueItem]) -> [SyncQueueItem] {
            var deduplicatedItems: [SyncQueueItem] = []
            var seenNoteOperations: [UUID: [(SyncQueueItem.OperationType, Date)]] = [:]

            // Sort by timestamp to process in chronological order
            let sortedItems = items.sorted { $0.timestamp < $1.timestamp }

            for item in sortedItems {
                // Check if we've seen operations for this note
                if let operations = seenNoteOperations[item.noteId] {
                    // Check if current operation makes previous ones obsolete
                    let shouldAdd = true

                    for (prevOp, prevTime) in operations {
                        // Delete operation supersedes all previous operations ONLY if they were synced
                        if item.operation == .delete, prevTime < item.timestamp {
                            // Mark previous operations as deduplicated only if they were synced
                            for (index, existingItem) in deduplicatedItems.enumerated() {
                                if existingItem.noteId == item.noteId,
                                   existingItem.timestamp < item.timestamp,
                                   existingItem.hasBeenSynced
                                {
                                    deduplicatedItems[index] = existingItem.asDeduplicated()
                                }
                            }
                        }
                        // Update supersedes create ONLY if create was synced
                        else if item.operation == .update, prevOp == .create, prevTime < item.timestamp {
                            for (index, existingItem) in deduplicatedItems.enumerated() {
                                if existingItem.noteId == item.noteId,
                                   existingItem.operation == .create,
                                   existingItem.timestamp < item.timestamp,
                                   existingItem.hasBeenSynced
                                {
                                    deduplicatedItems[index] = existingItem.asDeduplicated()
                                }
                            }
                        }
                    }

                    if shouldAdd {
                        seenNoteOperations[item.noteId]?.append((item.operation, item.timestamp))
                        deduplicatedItems.append(item)
                    }
                } else {
                    seenNoteOperations[item.noteId] = [(item.operation, item.timestamp)]
                    deduplicatedItems.append(item)
                }
            }

            // Filter out deduplicated items
            return deduplicatedItems.filter { !$0.isDeduplicated }
        }

        // MARK: - Processing State

        public func setProcessing(_ processing: Bool) {
            processingLock.lock()
            defer { processingLock.unlock() }

            DispatchQueue.main.async {
                self.isProcessing = processing
            }
        }
    }

    // MARK: - Error Types

    public enum QueueError: LocalizedError {
        case queueFull
        case itemNotFound
        case persistenceFailure

        public var errorDescription: String? {
            switch self {
            case .queueFull:
                "Sync queue is full. Please wait for pending operations to complete."
            case .itemNotFound:
                "Queue item not found."
            case .persistenceFailure:
                "Failed to persist queue state."
            }
        }
    }

#endif
