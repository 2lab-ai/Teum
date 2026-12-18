#if os(iOS) && !EXTENSION

    import Foundation

    // UI-facing value types for GitHub sync status. (Extracted from the former
    // GitHubSyncViewModel, which was a dead forwarder; these structs remain live —
    // used by GitHubSyncStateManager and GitHubSyncService.)

    // MARK: - Sync Status Info

    public struct SyncStatusInfo {
        public let isEnabled: Bool
        public let lastSyncText: String
        public let notesCount: Int
        public let repoName: String?
        public let pendingCount: Int

        public init(isEnabled: Bool, lastSyncText: String, notesCount: Int, repoName: String?, pendingCount: Int) {
            self.isEnabled = isEnabled
            self.lastSyncText = lastSyncText
            self.notesCount = notesCount
            self.repoName = repoName
            self.pendingCount = pendingCount
        }
    }

    // MARK: - Storage Breakdown

    public struct StorageBreakdownItem: Identifiable {
        public let id = UUID()
        public let category: String
        public let size: String
        public let percentage: Double

        public init(category: String, size: String, percentage: Double) {
            self.category = category
            self.size = size
            self.percentage = percentage
        }
    }

#endif
