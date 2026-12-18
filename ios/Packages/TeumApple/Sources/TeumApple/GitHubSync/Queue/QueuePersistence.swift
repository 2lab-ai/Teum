#if os(iOS) && !EXTENSION
    import Foundation

    /// Handles persistence of the sync queue using UserDefaults
    public final class QueuePersistence {
        // MARK: - Constants

        private static let queueKey = "com.mono.github.sync.queue"
        private static let maxQueueSize = 1000
        private static let compactionThreshold = 100 // Compact when we have this many deduplicated items

        // MARK: - Properties

        private let userDefaults: UserDefaults
        private let encoder = JSONEncoder()
        private let decoder = JSONDecoder()
        private let lock = NSLock()

        // MARK: - Initialization

        public init(userDefaults: UserDefaults = .standard) {
            self.userDefaults = userDefaults

            // Configure encoder/decoder for optimal performance
            encoder.dateEncodingStrategy = .iso8601
            decoder.dateDecodingStrategy = .iso8601
        }

        // MARK: - Public Methods

        /// Load queue items from persistence
        public func loadQueue() -> [SyncQueueItem] {
            lock.lock()
            defer { lock.unlock() }

            guard let data = userDefaults.data(forKey: Self.queueKey) else {
                return []
            }

            do {
                let items = try decoder.decode([SyncQueueItem].self, from: data)
                return items
            } catch {
                MonoLogger.sync.error("Failed to decode queue: \(error)")
                // Clear corrupted data
                userDefaults.removeObject(forKey: Self.queueKey)
                return []
            }
        }

        /// Save queue items to persistence
        public func saveQueue(_ items: [SyncQueueItem]) {
            lock.lock()
            defer { lock.unlock() }

            // Apply size limit
            let itemsToSave = Array(items.prefix(Self.maxQueueSize))

            do {
                let data = try encoder.encode(itemsToSave)
                userDefaults.set(data, forKey: Self.queueKey)
            } catch {
                MonoLogger.sync.error("Failed to encode queue: \(error)")
            }
        }

        /// Compact the queue by removing deduplicated items and old failed items
        public func compactQueue(_ items: [SyncQueueItem]) -> [SyncQueueItem] {
            lock.lock()
            defer { lock.unlock() }

            var compactedItems: [SyncQueueItem] = []
            let cutoffDate = Date().addingTimeInterval(-7 * 24 * 60 * 60) // 7 days ago

            for item in items {
                // Skip deduplicated items
                if item.isDeduplicated {
                    continue
                }

                // Skip old failed items that exceeded retry limit
                if item.hasExceededRetryLimit,
                   let lastAttempt = item.lastAttemptDate,
                   lastAttempt < cutoffDate
                {
                    continue
                }

                compactedItems.append(item)
            }

            // If we removed significant items, save immediately
            if items.count - compactedItems.count > Self.compactionThreshold {
                saveQueue(compactedItems)
            }

            return compactedItems
        }

        /// Clear all persisted queue data
        public func clearQueue() {
            lock.lock()
            defer { lock.unlock() }

            userDefaults.removeObject(forKey: Self.queueKey)
        }

        /// Get queue statistics
        public func getQueueStats() -> QueueStats {
            let items = loadQueue()

            var stats = QueueStats()
            stats.totalItems = items.count

            for item in items {
                switch item.operation {
                case .create:
                    stats.createOperations += 1
                case .update:
                    stats.updateOperations += 1
                case .delete:
                    stats.deleteOperations += 1
                case .bulkSync:
                    stats.bulkSyncOperations += 1
                }

                if item.hasExceededRetryLimit {
                    stats.failedItems += 1
                } else if item.retryCount > 0 {
                    stats.retriedItems += 1
                }

                switch item.priority {
                case .urgent:
                    stats.urgentItems += 1
                case .high:
                    stats.highPriorityItems += 1
                case .normal:
                    stats.normalPriorityItems += 1
                case .low:
                    stats.lowPriorityItems += 1
                }
            }

            return stats
        }

        /// Migrate queue data if needed (for future format changes)
        public func migrateQueueIfNeeded() {
            // Placeholder for future migration logic
            // This would handle upgrading queue format between versions
        }
    }

    // MARK: - Queue Statistics

    public struct QueueStats {
        public var totalItems: Int = 0
        public var createOperations: Int = 0
        public var updateOperations: Int = 0
        public var deleteOperations: Int = 0
        public var bulkSyncOperations: Int = 0
        public var failedItems: Int = 0
        public var retriedItems: Int = 0
        public var urgentItems: Int = 0
        public var highPriorityItems: Int = 0
        public var normalPriorityItems: Int = 0
        public var lowPriorityItems: Int = 0

        public var description: String {
            """
            Queue Statistics:
            - Total Items: \(totalItems)
            - Operations: Create(\(createOperations)), Update(\(updateOperations)), Delete(\(deleteOperations)), Bulk(\(bulkSyncOperations))
            - Status: Failed(\(failedItems)), Retried(\(retriedItems))
            - Priority: Urgent(\(urgentItems)), High(\(highPriorityItems)), Normal(\(normalPriorityItems)), Low(\(lowPriorityItems))
            """
        }
    }

#endif
