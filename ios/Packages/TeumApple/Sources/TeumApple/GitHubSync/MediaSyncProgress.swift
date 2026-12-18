#if os(iOS) && !EXTENSION
    import Foundation

    /// Progress tracking for media synchronization
    public struct MediaSyncProgress: Equatable {
        public let totalFiles: Int
        public let processedFiles: Int
        public let totalSize: Int64
        public let processedSize: Int64
        public let currentFile: String?
        public let phase: SyncPhase
        public let warnings: [String]

        public enum SyncPhase: String {
            case collecting = "Collecting media files"
            case hashing = "Computing checksums"
            case deduplicating = "Removing duplicates"
            case uploading = "Uploading to GitHub"
            case downloading = "Downloading from GitHub"
            case completed = "Completed"
            case failed = "Failed"
        }

        public var percentComplete: Double {
            guard totalFiles > 0 else { return 0 }
            return Double(processedFiles) / Double(totalFiles)
        }

        public var formattedProgress: String {
            "\(processedFiles)/\(totalFiles) files"
        }

        public var formattedSize: String {
            let formatter = ByteCountFormatter()
            formatter.countStyle = .file
            let processed = formatter.string(fromByteCount: processedSize)
            let total = formatter.string(fromByteCount: totalSize)
            return "\(processed) / \(total)"
        }

        public init(
            totalFiles: Int = 0,
            processedFiles: Int = 0,
            totalSize: Int64 = 0,
            processedSize: Int64 = 0,
            currentFile: String? = nil,
            phase: SyncPhase = .collecting,
            warnings: [String] = []
        ) {
            self.totalFiles = totalFiles
            self.processedFiles = processedFiles
            self.totalSize = totalSize
            self.processedSize = processedSize
            self.currentFile = currentFile
            self.phase = phase
            self.warnings = warnings
        }
    }

#endif
