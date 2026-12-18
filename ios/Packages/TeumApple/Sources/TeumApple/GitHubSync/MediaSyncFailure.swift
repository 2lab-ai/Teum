#if os(iOS) && !EXTENSION
    import Foundation

    /// Represents a failure that occurred during media synchronization
    public struct MediaSyncFailure: Equatable {
        /// Number of media files that failed to sync
        public let failedCount: Int

        /// Total number of media files attempted to sync
        public let totalCount: Int

        /// Human-readable error message
        public let errorMessage: String

        /// List of failed file names for debugging
        public let failedFiles: [String]

        /// Timestamp when the error occurred
        public let timestamp: Date

        /// Whether this is a network-related error
        public var isNetworkError: Bool {
            errorMessage.lowercased().contains("network") ||
                errorMessage.lowercased().contains("connection") ||
                errorMessage.lowercased().contains("timeout")
        }

        /// Whether this is a storage-related error
        public var isStorageError: Bool {
            errorMessage.lowercased().contains("storage") ||
                errorMessage.lowercased().contains("space") ||
                errorMessage.lowercased().contains("quota")
        }

        /// Success rate as a percentage
        public var successRate: Double {
            guard totalCount > 0 else { return 100.0 }
            let successCount = totalCount - failedCount
            return (Double(successCount) / Double(totalCount)) * 100.0
        }

        /// User-friendly description of the error
        public var userFriendlyDescription: String {
            if failedCount == totalCount {
                "All media files failed to sync"
            } else if failedCount == 1 {
                "1 media file failed to sync"
            } else {
                "\(failedCount) media files failed to sync"
            }
        }

        /// Detailed description for debugging
        public var detailedDescription: String {
            var description = userFriendlyDescription

            if isNetworkError {
                description += " (Network issue)"
            } else if isStorageError {
                description += " (Storage issue)"
            }

            if !failedFiles.isEmpty {
                let fileList = failedFiles.prefix(3).joined(separator: ", ")
                let moreText = failedFiles.count > 3 ? " and \(failedFiles.count - 3) more" : ""
                description += "\nFailed files: \(fileList)\(moreText)"
            }

            return description
        }

        public init(
            failedCount: Int,
            totalCount: Int,
            errorMessage: String,
            failedFiles: [String] = [],
            timestamp: Date = Date()
        ) {
            self.failedCount = failedCount
            self.totalCount = totalCount
            self.errorMessage = errorMessage
            self.failedFiles = failedFiles
            self.timestamp = timestamp
        }
    }

#endif // os(iOS) && !EXTENSION
