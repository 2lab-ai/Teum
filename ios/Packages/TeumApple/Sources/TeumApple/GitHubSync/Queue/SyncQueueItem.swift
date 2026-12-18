#if os(iOS) && !EXTENSION
    import Foundation

    /// Represents a sync operation in the queue
    public struct SyncQueueItem: Codable, Equatable, Identifiable {
        // MARK: - Operation Types

        public enum OperationType: String, Codable {
            case create
            case update
            case delete
            case bulkSync // For full sync operations
        }

        // MARK: - Priority Levels

        public enum Priority: Int, Codable, Comparable {
            case low = 0
            case normal = 1
            case high = 2
            case urgent = 3

            public static func < (lhs: Priority, rhs: Priority) -> Bool {
                lhs.rawValue < rhs.rawValue
            }
        }

        // MARK: - Properties

        public let id: UUID
        public let noteId: UUID
        public let operation: OperationType
        public let timestamp: Date
        public var retryCount: Int
        public let priority: Priority
        public var lastAttemptDate: Date?
        public var error: String?

        // Optional payload for the operation
        public var payload: Data?

        // Track if this item has been deduplicated
        public var isDeduplicated: Bool = false

        // Track if this item is currently being processed
        public var isProcessing: Bool = false

        // Track if this item has been successfully synced
        public var hasBeenSynced: Bool = false

        // MARK: - Computed Properties

        /// Maximum retry attempts before giving up
        public static let maxRetryCount = 3

        /// Check if item has exceeded retry limit
        public var hasExceededRetryLimit: Bool {
            retryCount >= Self.maxRetryCount
        }

        /// Calculate next retry delay using exponential backoff
        public var nextRetryDelay: TimeInterval {
            let baseDelay: TimeInterval = 2.0
            return baseDelay * pow(2.0, Double(retryCount))
        }

        /// Check if item is ready for retry
        public var isReadyForRetry: Bool {
            // Don't retry if currently processing
            if isProcessing { return false }

            guard let lastAttempt = lastAttemptDate else { return true }
            let timeSinceLastAttempt = Date().timeIntervalSince(lastAttempt)
            return timeSinceLastAttempt >= nextRetryDelay
        }

        // MARK: - Initialization

        public init(
            id: UUID = UUID(),
            noteId: UUID,
            operation: OperationType,
            timestamp: Date = Date(),
            retryCount: Int = 0,
            priority: Priority = .normal,
            lastAttemptDate: Date? = nil,
            error: String? = nil,
            payload: Data? = nil
        ) {
            self.id = id
            self.noteId = noteId
            self.operation = operation
            self.timestamp = timestamp
            self.retryCount = retryCount
            self.priority = priority
            self.lastAttemptDate = lastAttemptDate
            self.error = error
            self.payload = payload
        }

        // MARK: - Methods

        /// Create a copy with incremented retry count
        public func incrementRetry(withError: String? = nil) -> SyncQueueItem {
            var copy = self
            copy.retryCount += 1
            copy.lastAttemptDate = Date()
            copy.error = withError
            return copy
        }

        /// Create a copy marked as deduplicated
        public func asDeduplicated() -> SyncQueueItem {
            var copy = self
            copy.isDeduplicated = true
            return copy
        }

        /// Check if this item supersedes another item
        public func supersedes(_ other: SyncQueueItem) -> Bool {
            // Same note, newer timestamp, and compatible operations
            guard noteId == other.noteId else { return false }
            guard timestamp > other.timestamp else { return false }

            // Operation precedence rules
            switch (operation, other.operation) {
            case (.delete, _):
                // Delete supersedes all operations
                return true
            case (.update, .create), (.update, .update):
                // Update supersedes create or update
                return true
            case (.create, .create):
                // Newer create supersedes older create
                return true
            default:
                return false
            }
        }
    }

    // MARK: - Comparable

    extension SyncQueueItem: Comparable {
        public static func < (lhs: SyncQueueItem, rhs: SyncQueueItem) -> Bool {
            // First sort by priority (higher priority first)
            if lhs.priority != rhs.priority {
                return lhs.priority > rhs.priority
            }

            // Then by timestamp (older first for FIFO within same priority)
            return lhs.timestamp < rhs.timestamp
        }
    }

    // MARK: - CustomStringConvertible

    extension SyncQueueItem: CustomStringConvertible {
        public var description: String {
            "SyncQueueItem(id: \(id.uuidString.prefix(8)), noteId: \(noteId.uuidString.prefix(8)), operation: \(operation.rawValue), priority: \(priority), retries: \(retryCount))"
        }
    }

#endif
