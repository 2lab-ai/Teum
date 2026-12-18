#if !EXTENSION
    import TeumCore
    import Foundation

    /// Manifest file for tracking media-note relationships and deduplication
    /// Stored as .2lab-manifest.json in the repository root
    public struct MediaSyncManifest: Codable {
        // MARK: - Properties

        /// Manifest version for backward compatibility
        public let version: String

        /// Creation timestamp
        public let createdAt: Date

        /// Last update timestamp
        public var updatedAt: Date

        /// Mapping of note IDs to their media entries
        public private(set) var noteMediaMap: [UUID: [MediaEntry]]

        /// Mapping of hash to file information for deduplication
        public private(set) var hashMap: [String: HashEntry]

        /// Text overlays for attachments
        public private(set) var textOverlays: [UUID: String]

        /// Statistics
        public private(set) var stats: ManifestStats

        // MARK: - Initialization

        public init() {
            version = SyncFormatVersion.mediaManifest
            createdAt = Date()
            updatedAt = Date()
            noteMediaMap = [:]
            hashMap = [:]
            textOverlays = [:]
            stats = ManifestStats()
        }

        // MARK: - Public Methods

        /// Add a media entry to the manifest
        public mutating func addMediaEntry(
            noteId: UUID,
            attachmentId: UUID,
            version: TeumCore.MediaVersion,
            hash: String,
            remotePath: String,
            originalFileName: String,
            fileSize: Int64
        ) {
            let entry = MediaEntry(
                attachmentId: attachmentId,
                version: versionString(version),
                hash: hash,
                remotePath: remotePath,
                originalFileName: originalFileName,
                fileSize: fileSize
            )

            // Add to note map
            if noteMediaMap[noteId] == nil {
                noteMediaMap[noteId] = []
            }
            noteMediaMap[noteId]?.append(entry)

            // Add to hash map
            if hashMap[hash] == nil {
                hashMap[hash] = HashEntry(
                    hash: hash,
                    remotePath: remotePath,
                    fileSize: fileSize,
                    firstSeenDate: Date(),
                    referenceCount: 0
                )
            }
            hashMap[hash]?.referenceCount += 1

            // Update stats
            stats.totalEntries += 1
            stats.totalSize += fileSize
            if hashMap[hash]?.referenceCount == 1 {
                stats.uniqueFiles += 1
            }

            updatedAt = Date()
        }

        /// Add a duplicate reference (file already exists with same hash)
        public mutating func addDuplicateReference(
            noteId: UUID,
            attachmentId: UUID,
            version: TeumCore.MediaVersion,
            hash: String
        ) {
            guard let hashEntry = hashMap[hash] else { return }

            let entry = MediaEntry(
                attachmentId: attachmentId,
                version: versionString(version),
                hash: hash,
                remotePath: hashEntry.remotePath,
                originalFileName: "", // Will be filled from original entry
                fileSize: hashEntry.fileSize
            )

            // Add to note map
            if noteMediaMap[noteId] == nil {
                noteMediaMap[noteId] = []
            }
            noteMediaMap[noteId]?.append(entry)

            // Update hash reference count
            hashMap[hash]?.referenceCount += 1

            // Update stats
            stats.duplicateReferences += 1

            updatedAt = Date()
        }

        /// Add text overlay for an attachment
        public mutating func addTextOverlay(attachmentId: UUID, text: String) {
            textOverlays[attachmentId] = text
            updatedAt = Date()
        }

        /// Get all media entries for a note
        public func entriesForNote(_ noteId: UUID) -> [MediaEntry]? {
            noteMediaMap[noteId]
        }

        /// Get hash entry for deduplication check
        public func hashEntry(for hash: String) -> HashEntry? {
            hashMap[hash]
        }

        /// Get text overlay for an attachment
        public func textOverlay(for attachmentId: UUID) -> String? {
            textOverlays[attachmentId]
        }

        /// Check if manifest is empty
        public var isEmpty: Bool {
            noteMediaMap.isEmpty
        }

        /// Get duplicate count
        public var duplicateCount: Int {
            stats.duplicateReferences
        }

        /// Validate manifest integrity
        public func validate() -> [ValidationIssue] {
            var issues: [ValidationIssue] = []

            // Check for orphaned hash entries
            let referencedHashes = Set(noteMediaMap.values.flatMap { $0 }.map(\.hash))
            let storedHashes = Set(hashMap.keys)

            let orphanedHashes = storedHashes.subtracting(referencedHashes)
            if !orphanedHashes.isEmpty {
                issues.append(.orphanedHashes(count: orphanedHashes.count))
            }

            // Check for missing hash entries
            let missingHashes = referencedHashes.subtracting(storedHashes)
            if !missingHashes.isEmpty {
                issues.append(.missingHashEntries(count: missingHashes.count))
            }

            // Check reference counts
            var calculatedReferences: [String: Int] = [:]
            for entries in noteMediaMap.values {
                for entry in entries {
                    calculatedReferences[entry.hash, default: 0] += 1
                }
            }

            for (hash, count) in calculatedReferences {
                if let hashEntry = hashMap[hash], hashEntry.referenceCount != count {
                    issues.append(.incorrectReferenceCount(hash: hash, expected: count, actual: hashEntry.referenceCount))
                }
            }

            return issues
        }

        /// Clean up orphaned entries
        public mutating func cleanup() {
            let referencedHashes = Set(noteMediaMap.values.flatMap { $0 }.map(\.hash))

            // Remove orphaned hash entries
            hashMap = hashMap.filter { referencedHashes.contains($0.key) }

            // Recalculate stats
            recalculateStats()

            updatedAt = Date()
        }

        // MARK: - Private Methods

        private mutating func recalculateStats() {
            stats.totalEntries = noteMediaMap.values.flatMap { $0 }.count
            stats.uniqueFiles = hashMap.count
            stats.totalSize = hashMap.values.reduce(0) { $0 + $1.fileSize }

            // Count duplicates
            stats.duplicateReferences = 0
            for hashEntry in hashMap.values where hashEntry.referenceCount > 1 {
                stats.duplicateReferences += hashEntry.referenceCount - 1
            }
        }

        private func versionString(_ version: TeumCore.MediaVersion) -> String {
            switch version {
            case .original:
                "original"
            case .optimized:
                "optimized"
            case .thumbnail:
                "thumbnail"
            }
        }

        // MARK: - Nested Types

        /// Entry for a single media file
        public struct MediaEntry: Codable {
            public let attachmentId: UUID
            public let version: String
            public let hash: String
            public let remotePath: String
            public let originalFileName: String
            public let fileSize: Int64
        }

        /// Hash entry for deduplication tracking
        public struct HashEntry: Codable {
            public let hash: String
            public let remotePath: String
            public let fileSize: Int64
            public let firstSeenDate: Date
            public var referenceCount: Int
        }

        /// Manifest statistics
        public struct ManifestStats: Codable {
            public var totalEntries: Int = 0
            public var uniqueFiles: Int = 0
            public var duplicateReferences: Int = 0
            public var totalSize: Int64 = 0

            public var formattedSize: String {
                let formatter = ByteCountFormatter()
                formatter.countStyle = .file
                return formatter.string(fromByteCount: totalSize)
            }

            public var deduplicationRatio: Double {
                guard totalEntries > 0 else { return 0 }
                return Double(uniqueFiles) / Double(totalEntries)
            }

            public var spaceSaved: Int64 {
                guard duplicateReferences > 0 else { return 0 }
                // Approximate space saved by deduplication
                return Int64(duplicateReferences) * (totalSize / Int64(max(uniqueFiles, 1)))
            }
        }

        /// Validation issues
        public enum ValidationIssue {
            case orphanedHashes(count: Int)
            case missingHashEntries(count: Int)
            case incorrectReferenceCount(hash: String, expected: Int, actual: Int)

            public var description: String {
                switch self {
                case let .orphanedHashes(count):
                    "\(count) orphaned hash entries found"
                case let .missingHashEntries(count):
                    "\(count) missing hash entries"
                case let .incorrectReferenceCount(hash, expected, actual):
                    "Incorrect reference count for \(hash.prefix(8)): expected \(expected), got \(actual)"
                }
            }
        }
    }

    // MARK: - Manifest Loading and Saving

    public extension MediaSyncManifest {
        /// Load manifest from data
        static func load(from data: Data) throws -> MediaSyncManifest {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(MediaSyncManifest.self, from: data)
        }

        /// Save manifest to data
        func save() throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            return try encoder.encode(self)
        }

        /// Merge with another manifest (for incremental updates)
        mutating func merge(with other: MediaSyncManifest) {
            // Merge note media map
            for (noteId, entries) in other.noteMediaMap {
                if noteMediaMap[noteId] == nil {
                    noteMediaMap[noteId] = entries
                } else {
                    // Merge entries, avoiding duplicates
                    let existingHashes = Set(noteMediaMap[noteId]?.map(\.hash) ?? [])
                    let newEntries = entries.filter { !existingHashes.contains($0.hash) }
                    noteMediaMap[noteId]?.append(contentsOf: newEntries)
                }
            }

            // Merge hash map
            for (hash, entry) in other.hashMap {
                if hashMap[hash] == nil {
                    hashMap[hash] = entry
                } else {
                    // Update reference count
                    hashMap[hash]?.referenceCount += entry.referenceCount
                }
            }

            // Merge text overlays
            textOverlays.merge(other.textOverlays) { _, new in new }

            // Recalculate stats
            recalculateStats()

            updatedAt = Date()
        }
    }

#endif
