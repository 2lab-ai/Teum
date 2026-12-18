#if os(iOS) && !EXTENSION
    import TeumCore
    import Foundation

    /// Handles individual note sync operations to GitHub
    public final class IndividualNoteSyncOperation {
        // MARK: - Properties

        private let repositoryManager: GitHubRepositoryManagerProtocol
        private let encryptor: EncryptionServiceProtocol
        private let dataFormatter: SyncDataFormatter
        private let stateManager: GitHubSyncStateManagerProtocol

        private let repoName: String
        private let username: String
        private let token: String

        // MARK: - Configuration

        /// Maximum number of concurrent upload operations
        public static let maxConcurrentUploads = 10

        /// Directory path for individual note files
        private static let notesDirectory = "notes"

        // MARK: - Initialization

        public init(
            repositoryManager: GitHubRepositoryManagerProtocol,
            encryptor: EncryptionServiceProtocol,
            dataFormatter: SyncDataFormatter,
            stateManager: GitHubSyncStateManagerProtocol,
            repoName: String,
            username: String,
            token: String
        ) {
            self.repositoryManager = repositoryManager
            self.encryptor = encryptor
            self.dataFormatter = dataFormatter
            self.stateManager = stateManager
            self.repoName = repoName
            self.username = username
            self.token = token
        }

        // MARK: - Single Note Operations

        /// Sync a single note to GitHub
        public func syncNote(_ note: DayNote) async throws -> SyncResult {
            let startTime = Date()

            do {
                // Prepare note data
                let noteData = try dataFormatter.prepareSyncDataSync(notes: [note])
                MonoLogger.sync.debug("[NoteEncrypt] Preparing encryption for note=\(note.id) plainBytes=\(noteData.count)")

                // Encrypt the note data
                guard let encryptedData = encryptor.encrypt(noteData) else {
                    throw IndividualSyncError.encryptionFailed(noteId: note.id)
                }

                // Round-trip verification (fail fast if encryption is inconsistent)
                let roundTrip = encryptor.decrypt(encryptedData)
                guard roundTrip == noteData else {
                    MonoLogger.sync.error("[NoteEncrypt] Round-trip mismatch for note=\(note.id)")
                    throw IndividualSyncError.encryptionFailed(noteId: note.id)
                }
                MonoLogger.sync.debug("[NoteEncrypt] Encrypted note=\(note.id) encBytes=\(encryptedData.count)")

                // Generate file path for the note (partitioned by year/month)
                let filePath = PathBuilder.shared.note(noteId: note.id, date: note.date)

                // Upload to GitHub
                try await repositoryManager.uploadToGitHub(
                    encryptedData,
                    path: filePath,
                    token: token,
                    repoName: repoName,
                    username: username
                )

                let duration = Date().timeIntervalSince(startTime)

                return SyncResult(
                    noteId: note.id,
                    success: true,
                    filePath: filePath,
                    fileSize: encryptedData.count,
                    duration: duration,
                    error: nil
                )
            } catch {
                let duration = Date().timeIntervalSince(startTime)

                return SyncResult(
                    noteId: note.id,
                    success: false,
                    filePath: nil,
                    fileSize: 0,
                    duration: duration,
                    error: error
                )
            }
        }

        /// Delete a note from GitHub
        public func deleteNote(noteId: UUID) async throws {
            // Also try year/month partitioned paths for last 24 months (best-effort)
            let cal = Calendar(identifier: .gregorian)
            let now = Date()
            for offset in 0 ..< 24 {
                if let dateTime = cal.date(byAdding: .month, value: -offset, to: now) {
                    let ymPath = PathBuilder.shared.note(noteId: noteId, date: dateTime)
                    do {
                        try await repositoryManager.deleteFromGitHub(
                            path: ymPath,
                            token: token,
                            repoName: repoName,
                            username: username,
                            message: "Delete note \(noteId)"
                        )
                    } catch { continue }
                }
            }
        }

        // MARK: - Batch Operations

        /// Process multiple notes in parallel with concurrency limit
        public func syncBatch(_ notes: [DayNote]) async -> BatchSyncResult {
            let startTime = Date()
            var results: [SyncResult] = []

            // Use TaskGroup for concurrent uploads with limit
            await withTaskGroup(of: SyncResult.self) { group in
                // Add tasks up to the concurrent limit
                for (index, note) in notes.enumerated() {
                    // Limit concurrent operations
                    if index >= Self.maxConcurrentUploads {
                        // Wait for one to complete before adding more
                        if let result = await group.next() {
                            results.append(result)
                        }
                    }

                    group.addTask { [weak self] in
                        guard let self else {
                            return SyncResult(
                                noteId: note.id,
                                success: false,
                                filePath: nil,
                                fileSize: 0,
                                duration: 0,
                                error: IndividualSyncError.operationCancelled
                            )
                        }

                        do {
                            return try await syncNote(note)
                        } catch {
                            return SyncResult(
                                noteId: note.id,
                                success: false,
                                filePath: nil,
                                fileSize: 0,
                                duration: 0,
                                error: error
                            )
                        }
                    }
                }

                // Collect remaining results
                for await result in group {
                    results.append(result)
                }
            }

            let duration = Date().timeIntervalSince(startTime)
            let successCount = results.filter(\.success).count
            let failureCount = results.filter { !$0.success }.count
            let totalSize = results.reduce(0) { $0 + $1.fileSize }

            return BatchSyncResult(
                totalNotes: notes.count,
                successCount: successCount,
                failureCount: failureCount,
                results: results,
                totalDuration: duration,
                totalSize: totalSize
            )
        }

        /// Process sync queue items in batch
        public func processSyncQueueBatch(_ items: [SyncQueueItem], notes: [UUID: DayNote]) async -> BatchQueueResult {
            let startTime = Date()
            var processedItems: [(SyncQueueItem, SyncResult)] = []

            await withTaskGroup(of: (SyncQueueItem, SyncResult).self) { group in
                // Process items based on operation type
                for (index, item) in items.enumerated() {
                    // Limit concurrent operations
                    if index >= Self.maxConcurrentUploads {
                        if let result = await group.next() {
                            processedItems.append(result)
                        }
                    }

                    group.addTask { [weak self] in
                        guard let self else {
                            let errorResult = SyncResult(
                                noteId: item.noteId,
                                success: false,
                                filePath: nil,
                                fileSize: 0,
                                duration: 0,
                                error: IndividualSyncError.operationCancelled
                            )
                            return (item, errorResult)
                        }

                        let result: SyncResult

                        switch item.operation {
                        case .create, .update:
                            if let note = notes[item.noteId] {
                                do {
                                    result = try await syncNote(note)
                                } catch {
                                    result = SyncResult(
                                        noteId: note.id,
                                        success: false,
                                        filePath: nil,
                                        fileSize: 0,
                                        duration: 0,
                                        error: error
                                    )
                                }
                            } else {
                                result = SyncResult(
                                    noteId: item.noteId,
                                    success: false,
                                    filePath: nil,
                                    fileSize: 0,
                                    duration: 0,
                                    error: IndividualSyncError.noteNotFound(noteId: item.noteId)
                                )
                            }
                        case .delete:
                            do {
                                try await deleteNote(noteId: item.noteId)
                                result = SyncResult(
                                    noteId: item.noteId,
                                    success: true,
                                    filePath: nil,
                                    fileSize: 0,
                                    duration: 0,
                                    error: nil
                                )
                            } catch {
                                result = SyncResult(
                                    noteId: item.noteId,
                                    success: false,
                                    filePath: nil,
                                    fileSize: 0,
                                    duration: 0,
                                    error: error
                                )
                            }
                        case .bulkSync:
                            // Bulk sync should be handled separately
                            result = SyncResult(
                                noteId: item.noteId,
                                success: false,
                                filePath: nil,
                                fileSize: 0,
                                duration: 0,
                                error: IndividualSyncError.unsupportedOperation
                            )
                        }

                        return (item, result)
                    }
                }

                // Collect remaining results
                for await result in group {
                    processedItems.append(result)
                }
            }

            let duration = Date().timeIntervalSince(startTime)

            return BatchQueueResult(
                processedItems: processedItems,
                totalDuration: duration
            )
        }

    }

    // MARK: - Result Types

    /// Result of a single note sync operation
    public struct SyncResult {
        public let noteId: UUID
        public let success: Bool
        public let filePath: String?
        public let fileSize: Int
        public let duration: TimeInterval
        public let error: Error?
    }

    /// Result of a batch sync operation
    public struct BatchSyncResult {
        public let totalNotes: Int
        public let successCount: Int
        public let failureCount: Int
        public let results: [SyncResult]
        public let totalDuration: TimeInterval
        public let totalSize: Int

        public var successRate: Double {
            guard totalNotes > 0 else { return 0 }
            return Double(successCount) / Double(totalNotes)
        }

        public var averageDuration: TimeInterval {
            guard totalNotes > 0 else { return 0 }
            return totalDuration / Double(totalNotes)
        }
    }

    /// Result of processing sync queue items
    public struct BatchQueueResult {
        public let processedItems: [(SyncQueueItem, SyncResult)]
        public let totalDuration: TimeInterval

        public var successItems: [(SyncQueueItem, SyncResult)] {
            processedItems.filter(\.1.success)
        }

        public var failedItems: [(SyncQueueItem, SyncResult)] {
            processedItems.filter { !$0.1.success }
        }
    }

    // MARK: - Error Types

    public enum IndividualSyncError: LocalizedError {
        case encryptionFailed(noteId: UUID)
        case decryptionFailed(noteId: UUID)
        case noteNotFound(noteId: UUID)
        case uploadFailed(noteId: UUID, underlying: Error)
        case operationCancelled
        case unsupportedOperation

        public var errorDescription: String? {
            switch self {
            case let .encryptionFailed(noteId):
                "Failed to encrypt note \(noteId.uuidString.prefix(8))"
            case let .decryptionFailed(noteId):
                "Failed to decrypt note \(noteId.uuidString.prefix(8))"
            case let .noteNotFound(noteId):
                "Note \(noteId.uuidString.prefix(8)) not found"
            case let .uploadFailed(noteId, error):
                "Failed to upload note \(noteId.uuidString.prefix(8)): \(error.localizedDescription)"
            case .operationCancelled:
                "Sync operation was cancelled"
            case .unsupportedOperation:
                "Operation type not supported for individual sync"
            }
        }
    }

#endif
