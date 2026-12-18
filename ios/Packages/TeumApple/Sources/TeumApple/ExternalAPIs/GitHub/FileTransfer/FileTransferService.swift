#if os(iOS) && !EXTENSION
    import CryptoKit
    import TeumCore
    import Foundation
    import TeumCore
    import os.log

    // MARK: - File Transfer Service

    /// Unified service for transferring all types of files (audio, media, backup) to GitHub
    /// Simplifies and consolidates duplicate logic from AudioSyncService and MediaSyncService
    public final class FileTransferService {
        // MARK: - Constants

        private static let maxFileSize: Int64 = 25 * 1024 * 1024 // 25MB GitHub limit
        private static let defaultBatchSize = 3
        private static let maxRetryAttempts = 3
        private static let baseRetryDelay: TimeInterval = 1.5

        // MARK: - Properties

        public private(set) var transferProgress: TransferProgress?
        public private(set) var isTransferring = false
        public private(set) var aggregateProgress: AggregateProgress?
        private let progressHandler: ((TransferProgress?) -> Void)?
        private let aggregateProgressHandler: ((AggregateProgress?) -> Void)?
        private let stateHandler: ((Bool) -> Void)?

        private let contentService: GitHubContentService
        private let encryptionAdapter: EncryptionAdapter
        private let seedWords: [String]
        private var didVerifyNoteRoundTrip = false
        private let pathBuilder = PathBuilder.shared

        // MARK: - Initialization

        public init(
            seedWords: [String],
            progressHandler: ((TransferProgress?) -> Void)? = nil,
            aggregateProgressHandler: ((AggregateProgress?) -> Void)? = nil,
            stateHandler: ((Bool) -> Void)? = nil
        ) throws {
            contentService = GitHubContentService.shared
            encryptionAdapter = try EncryptionAdapter(seedWords: seedWords)
            self.seedWords = seedWords
            self.progressHandler = progressHandler
            self.aggregateProgressHandler = aggregateProgressHandler
            self.stateHandler = stateHandler
        }

        // MARK: - Debug helpers (non-sensitive fingerprints)

        private static func sha256Hex(_ data: Data) -> String {
            let h = SHA256.hash(data: data)
            return h.map { String(format: "%02x", $0) }.joined()
        }

        // MARK: - Public Methods

        /// Upload files with unified progress tracking
        public func uploadFiles(_ tasks: [TransferTask]) async throws {
            guard !tasks.isEmpty else { return }

            updateTransferState(true)
            defer {
                updateTransferState(false)
                updateAggregateProgress(nil)
                updateTransferProgress(nil)
            }

            let startTime = Date()
            let totalBytes = tasks.reduce(0) { $0 + $1.size }
            var bytesTransferred: Int64 = 0
            var completedTasks = 0
            var failedTasks = 0
            let activeTransfers: [TransferProgress] = []

            // Update initial aggregate progress
            updateAggregateProgress(AggregateProgress(
                totalTasks: tasks.count,
                completedTasks: 0,
                failedTasks: 0,
                totalBytes: totalBytes,
                bytesTransferred: 0,
                activeTransfers: [],
                startTime: startTime
            ))

            // Sort tasks by priority
            let sortedTasks = tasks.sorted { $0.priority > $1.priority }

            // Process tasks in batches
            let batches = createBatches(from: sortedTasks, batchSize: Self.defaultBatchSize)

            for batch in batches {
                // Process batch concurrently
                await withTaskGroup(of: TransferResult.self) { group in
                    for task in batch {
                        group.addTask { [weak self] in
                            await self?.processTask(task) ?? .skipped(task, reason: "Service deallocated")
                        }
                    }

                    // Collect results
                    for await result in group {
                        switch result {
                        case let .success(task):
                            completedTasks += 1
                            bytesTransferred += task.size
                            MonoLogger.sync.info("Successfully uploaded: \(task.remotePath)")

                        case let .failure(task, error):
                            failedTasks += 1
                            MonoLogger.sync.error("Failed to upload \(task.remotePath): \(error)")

                        case let .skipped(task, reason):
                            completedTasks += 1 // Count as completed but log the skip
                            MonoLogger.sync.info("Skipped \(task.remotePath): \(reason)")
                        }

                        // Update aggregate progress
                        updateAggregateProgress(AggregateProgress(
                            totalTasks: tasks.count,
                            completedTasks: completedTasks,
                            failedTasks: failedTasks,
                            totalBytes: totalBytes,
                            bytesTransferred: bytesTransferred,
                            activeTransfers: activeTransfers,
                            startTime: startTime,
                            estimatedTimeRemaining: calculateEstimatedTime(
                                bytesTransferred: bytesTransferred,
                                totalBytes: totalBytes,
                                startTime: startTime
                            )
                        ))
                    }
                }
            }

            // Check if any tasks failed
            if failedTasks > 0, completedTasks == 0 {
                throw TransferError.uploadFailed(
                    NSError(
                        domain: "FileTransfer",
                        code: -1,
                        userInfo: [NSLocalizedDescriptionKey: "All uploads failed"]
                    )
                )
            }

            MonoLogger.sync.info("Transfer completed: \(completedTasks) succeeded, \(failedTasks) failed")
        }

        /// Upload a set of tasks as a single commit
        public func uploadFilesAsSingleCommit(_ tasks: [TransferTask], commitMessage: String? = nil) async throws {
            guard !tasks.isEmpty else { return }
            updateTransferState(true)
            defer {
                updateTransferState(false)
                updateAggregateProgress(nil)
                updateTransferProgress(nil)
            }

            let startTime = Date()
            let totalBytes = tasks.reduce(0) { $0 + $1.size }
            updateAggregateProgress(AggregateProgress(
                totalTasks: tasks.count,
                completedTasks: 0,
                failedTasks: 0,
                totalBytes: totalBytes,
                bytesTransferred: 0,
                activeTransfers: [],
                startTime: startTime
            ))

            // Prepare encrypted payloads
            var filesToCommit: [(path: String, data: Data)] = []
            var processedBytes: Int64 = 0
            var failed = 0

            for task in tasks {
                // Prepare data
                let plain: Data
                if let d = task.data {
                    plain = d
                } else if let url = task.localPath, let d = try? Data(contentsOf: url) {
                    plain = d
                } else {
                    failed += 1
                    continue
                }

                // Encrypt based on file type, not extension
                // ALWAYS encrypt: backup, audio, media, thumbnail
                // NEVER encrypt: manifest
                let shouldEncrypt: Bool = task.fileType != .manifest
                let payload: Data
                if shouldEncrypt {
                    // Preflight skip via decrypt-compare
                    if let existing = try? await contentService.download(from: task.remotePath) {
                        let dec = encryptionAdapter.decrypt(existing)
                        if !dec.isEmpty, dec == plain {
                            MonoLogger.sync.info("⏭️  [Skip] Unchanged file: \(task.remotePath)")
                            continue
                        }
                    }
                    guard let enc = encryptionAdapter.encrypt(plain) else {
                        failed += 1
                        MonoLogger.sync.error("🔴 Failed to encrypt file: \(task.remotePath)")
                        continue
                    }
                    payload = enc
                    // Log encryption success with new format details
                    MonoLogger.sync.debug("🔐 Encrypted \(task.remotePath): \(plain.count) → \(enc.count) bytes (includes SHA256 hash)")

                    // Marker verification: round-trip check and debug diagnostics (hashes only — never seed-derived values)
                    if task.remotePath == BackupConfig.FilePaths.markerFile {
                        let plainSHA = Self.sha256Hex(plain)
                        let cipherSHA = Self.sha256Hex(enc)
                        do {
                            let decThrow = try encryptionAdapter.decryptThrowing(enc)
                            let decSHA = Self.sha256Hex(decThrow)
                            MonoLogger.sync.info("🔐 [MarkerVerify] OK | plain_len=\(plain.count) enc_len=\(enc.count) dec_len=\(decThrow.count) plain_sha=\(plainSHA) dec_sha=\(decSHA) cipher_sha=\(cipherSHA)")
                            if decThrow != plain {
                                MonoLogger.sync.error("🟥 [MarkerVerify] Round-trip mismatch for marker .2lab-backup.json")
                            }
                        } catch {
                            MonoLogger.sync.error("🟥 [MarkerVerify] Decrypt failure | plain_len=\(plain.count) enc_len=\(enc.count) plain_sha=\(plainSHA) cipher_sha=\(cipherSHA) error=\(error)")
                        }
                    }

                    // Verify note file round-trip (ensure every note file decrypts to original)
                    if task.remotePath.hasPrefix("notes/") && task.remotePath.hasSuffix(".enc") {
                        let dec = encryptionAdapter.decrypt(enc)
                        MonoLogger.sync.info("📝 [NoteVerify] path=\(task.remotePath) sizes plain=\(plain.count) enc=\(enc.count) dec=\(dec.count)")
                        if dec != plain {
                            MonoLogger.sync.error("🟥 [NoteVerify] Round-trip mismatch for note file")
                        } else {
                            MonoLogger.sync.debug("🟩 [NoteVerify] Round-trip OK for note file")
                        }
                        // Leave didVerifyNoteRoundTrip unchanged; verify all note files
                    }

                    // Verify audio/media round-trip (ensure decrypts to original before upload)
                    if task.remotePath.hasPrefix("audio/") || task.remotePath.hasPrefix("media/") {
                        let dec = encryptionAdapter.decrypt(enc)
                        MonoLogger.sync.info("🔁 [CryptoVerify] path=\(task.remotePath) sizes plain=\(plain.count) enc=\(enc.count) dec=\(dec.count)")
                        if dec != plain {
                            MonoLogger.sync.error("🟥 [CryptoVerify] Round-trip mismatch; skipping from commit")
                            failed += 1
                            continue
                        } else {
                            MonoLogger.sync.debug("🟩 [CryptoVerify] Round-trip OK")
                        }
                    }
                } else {
                    // Manifest preflight skip based on raw bytes
                    if let existing = try? await contentService.download(from: task.remotePath), existing == plain {
                        MonoLogger.sync.info("⏭️  [Skip] Unchanged manifest: \(task.remotePath)")
                        continue
                    }
                    payload = plain
                }

                filesToCommit.append((path: task.remotePath, data: payload))
                processedBytes += task.size

                updateAggregateProgress(AggregateProgress(
                    totalTasks: tasks.count,
                    completedTasks: filesToCommit.count,
                    failedTasks: failed,
                    totalBytes: totalBytes,
                    bytesTransferred: processedBytes,
                    activeTransfers: [],
                    startTime: startTime
                ))
            }

            // Commit all files in a single commit
            try await contentService.uploadBatchAsSingleCommit(files: filesToCommit, commitMessage: commitMessage)
        }

        /// Download files with unified progress tracking
        public func downloadFiles(_ tasks: [TransferTask]) async throws -> [TransferTask: Data] {
            guard !tasks.isEmpty else { return [:] }

            updateTransferState(true)
            defer {
                updateTransferState(false)
                updateAggregateProgress(nil)
                updateTransferProgress(nil)
            }

            var results: [TransferTask: Data] = [:]
            let startTime = Date()
            let totalBytes = tasks.reduce(0) { $0 + $1.size }
            var bytesTransferred: Int64 = 0
            var completedTasks = 0
            var failedTasks = 0

            // Update initial aggregate progress
            updateAggregateProgress(AggregateProgress(
                totalTasks: tasks.count,
                completedTasks: 0,
                failedTasks: 0,
                totalBytes: totalBytes,
                bytesTransferred: 0,
                activeTransfers: [],
                startTime: startTime
            ))

            for task in tasks {
                do {
                    // Update individual progress
                    updateTransferProgress(TransferProgress(
                        taskId: task.id,
                        bytesTransferred: 0,
                        totalBytes: task.size,
                        state: .downloading,
                        startTime: Date()
                    ))

                    // Download from GitHub
                    let downloadedData = try await contentService.download(from: task.remotePath)

                    // Decrypt data if needed (based on file type)
                    // ALWAYS decrypt: backup, audio, media, thumbnail
                    // NEVER decrypt: manifest
                    let finalData: Data
                    if task.fileType != .manifest {
                        // Decrypt encrypted file types using throwing version for better error handling
                        do {
                            finalData = try encryptionAdapter.decryptThrowing(downloadedData)
                            MonoLogger.sync.debug("Successfully decrypted \(task.remotePath) (\(finalData.count) bytes)")
                        } catch {
                            // Log specific error details
                            MonoLogger.sync.error("🔴 Decryption failed for \(task.remotePath): \(error)")
                            throw TransferError.decryptionFailed(
                                NSError(domain: "FileTransfer", code: -1,
                                        userInfo: [NSLocalizedDescriptionKey: "Decryption failed: \(error.localizedDescription)"])
                            )
                        }
                    } else {
                        // Manifest files are not encrypted
                        finalData = downloadedData
                    }

                    results[task] = finalData
                    completedTasks += 1
                    bytesTransferred += task.size

                    // Update progress
                    updateTransferProgress(TransferProgress(
                        taskId: task.id,
                        bytesTransferred: task.size,
                        totalBytes: task.size,
                        state: .completed,
                        startTime: Date()
                    ))

                    MonoLogger.sync.info("Successfully downloaded: \(task.remotePath)")
                } catch {
                    failedTasks += 1
                    MonoLogger.sync.error("Failed to download \(task.remotePath): \(error)")

                    // Update progress with error
                    updateTransferProgress(TransferProgress(
                        taskId: task.id,
                        bytesTransferred: 0,
                        totalBytes: task.size,
                        state: .failed,
                        startTime: Date(),
                        error: error
                    ))
                }

                // Update aggregate progress
                updateAggregateProgress(AggregateProgress(
                    totalTasks: tasks.count,
                    completedTasks: completedTasks,
                    failedTasks: failedTasks,
                    totalBytes: totalBytes,
                    bytesTransferred: bytesTransferred,
                    activeTransfers: [],
                    startTime: startTime,
                    estimatedTimeRemaining: calculateEstimatedTime(
                        bytesTransferred: bytesTransferred,
                        totalBytes: totalBytes,
                        startTime: startTime
                    )
                ))
            }

            return results
        }

        // MARK: - Private Methods

        /// Process a single transfer task with retry logic
        private func processTask(_ task: TransferTask) async -> TransferResult {
            // Check file size limit
            guard task.size <= Self.maxFileSize else {
                return .failure(task, TransferError.fileTooLarge(size: task.size, maxSize: Self.maxFileSize))
            }

            // Update progress: preparing
            updateTransferProgress(TransferProgress(
                taskId: task.id,
                bytesTransferred: 0,
                totalBytes: task.size,
                state: .preparing,
                startTime: Date()
            ))

            // Get data to upload
            let dataToUpload: Data
            if let data = task.data {
                dataToUpload = data
            } else if let localPath = task.localPath {
                do {
                    dataToUpload = try Data(contentsOf: localPath)
                } catch {
                    return .failure(task, TransferError.missingData)
                }
            } else {
                return .failure(task, TransferError.missingData)
            }

            // Prepare data for upload (encrypt if needed)
            let dataForUpload: Data

            // Encrypt based on file type
            // ALWAYS encrypt: backup, audio, media, thumbnail
            // NEVER encrypt: manifest
            if task.fileType != .manifest {
                // Preflight skip: if remote exists and decrypts to same plaintext, skip upload
                if let existing = try? await contentService.download(from: task.remotePath) {
                    let dec = encryptionAdapter.decrypt(existing)
                    if !dec.isEmpty, dec == dataToUpload {
                        return .skipped(task, reason: "unchanged")
                    }
                }
                // Update progress: encrypting
                updateTransferProgress(TransferProgress(
                    taskId: task.id,
                    bytesTransferred: 0,
                    totalBytes: task.size,
                    state: .encrypting,
                    startTime: Date()
                ))

                // Encrypt data
                guard let encryptedData = encryptionAdapter.encrypt(dataToUpload) else {
                    return .failure(task, TransferError.encryptionFailed(
                        NSError(domain: "FileTransfer", code: -1, userInfo: [NSLocalizedDescriptionKey: "Encryption failed"])
                    ))
                }
                // Round-trip verify before upload for all encrypted types
                if task.fileType == .audio || task.fileType == .media || task.fileType == .thumbnail || task.fileType == .backup {
                    let dec = encryptionAdapter.decrypt(encryptedData)
                    if dec != dataToUpload {
                        MonoLogger.sync.error("🟥 [CryptoVerify] Round-trip mismatch for \(task.remotePath)")
                        return .failure(task, TransferError.encryptionFailed(
                            NSError(domain: "FileTransfer", code: -2, userInfo: [NSLocalizedDescriptionKey: "Encryption round-trip mismatch"])
                        ))
                    } else {
                        MonoLogger.sync.debug("🟩 [CryptoVerify] Round-trip OK for \(task.remotePath)")
                    }
                }
                dataForUpload = encryptedData
            } else {
                // Manifest preflight skip based on raw bytes
                if let existing = try? await contentService.download(from: task.remotePath), existing == dataToUpload {
                    return .skipped(task, reason: "unchanged")
                }
                // Manifest files are not encrypted
                dataForUpload = dataToUpload
            }

            // Upload with retry
            var lastError: Error?
            for attempt in 0 ..< Self.maxRetryAttempts {
                // Update progress: uploading
                updateTransferProgress(TransferProgress(
                    taskId: task.id,
                    bytesTransferred: Int64(Double(task.size) * Double(attempt) / Double(Self.maxRetryAttempts)),
                    totalBytes: task.size,
                    state: .uploading,
                    startTime: Date()
                ))

                do {
                    let commitMessage = "Upload \(task.fileType.rawValue): \(task.remotePath.split(separator: "/").last ?? "file")"
                    try await contentService.upload(
                        data: dataForUpload,
                        to: task.remotePath,
                        commitMessage: commitMessage
                    )

                    // Update progress: completed
                    updateTransferProgress(TransferProgress(
                        taskId: task.id,
                        bytesTransferred: task.size,
                        totalBytes: task.size,
                        state: .completed,
                        startTime: Date()
                    ))

                    return .success(task)
                } catch {
                    lastError = error
                    MonoLogger.sync.warning("Upload attempt \(attempt + 1) failed for \(task.remotePath): \(error)")

                    if attempt < Self.maxRetryAttempts - 1 {
                        // Exponential backoff with jitter
                        let jitter = Double.random(in: 0.8 ... 1.2)
                        let delay = Self.baseRetryDelay * pow(2.0, Double(attempt)) * jitter
                        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    }
                }
            }

            // All retries exhausted
            return .failure(task, TransferError.uploadFailed(
                lastError ?? NSError(domain: "FileTransfer", code: -1, userInfo: [NSLocalizedDescriptionKey: "Upload failed after \(Self.maxRetryAttempts) attempts"])
            ))
        }

        /// Create batches for parallel processing
        private func createBatches(from tasks: [TransferTask], batchSize: Int) -> [[TransferTask]] {
            guard !tasks.isEmpty else { return [] }

            return stride(from: 0, to: tasks.count, by: batchSize).map { startIndex in
                let endIndex = min(startIndex + batchSize, tasks.count)
                return Array(tasks[startIndex ..< endIndex])
            }
        }

        /// Calculate estimated time remaining
        private func calculateEstimatedTime(bytesTransferred: Int64, totalBytes: Int64, startTime: Date) -> TimeInterval? {
            let elapsed = Date().timeIntervalSince(startTime)
            guard elapsed > 0, bytesTransferred > 0 else { return nil }

            let rate = Double(bytesTransferred) / elapsed
            guard rate > 0 else { return nil }

            let remaining = Double(totalBytes - bytesTransferred) / rate
            return remaining > 0 ? remaining : nil
        }
    }

    // MARK: - Convenience Methods for Specific File Types

    extension FileTransferService {
        /// Upload audio recordings for notes
        public func uploadAudioRecordings(
            _ recordings: [(note: DayNote, recording: AudioRecording)]
        ) async throws {
            let tasks = recordings.compactMap { note, recording -> TransferTask? in
                // Get audio file URL
                let audioService = AudioRecordingService.shared
                let recordingsDirectory = audioService.recordingsDirectory
                let fileURL = recordingsDirectory.appendingPathComponent(recording.fileName)

                // Build remote path
                let remotePath = pathBuilder.audio(
                    noteId: note.id.uuidString,
                    fileName: recording.fileName,
                    createdAt: recording.createdAt
                )

                return TransferTask(
                    fileType: .audio,
                    localPath: fileURL,
                    remotePath: remotePath,
                    size: Int64(recording.fileSize),
                    priority: .normal,
                    metadata: [
                        "noteId": note.id.uuidString,
                        "recordingId": recording.id.uuidString,
                        "duration": recording.duration,
                    ]
                )
            }

            try await uploadFiles(tasks)
        }

        /// Upload media attachments for notes
        public func uploadMediaAttachments(
            _ attachments: [(note: DayNote, attachment: MediaAttachment, version: TeumCore.MediaVersion)],
            mediaService: IMediaService
        ) async throws {
            let tasks = attachments.compactMap { note, attachment, version -> TransferTask? in
                // Get media URL
                guard let fileURL = mediaService.getMediaURL(for: attachment, version: version) else {
                    MonoLogger.sync.warning("Could not get URL for \(attachment.originalFileName) (\(version))")
                    return nil
                }

                // Build remote path and map version
                let pathVersion = mapFromDomainVersion(version)
                let remotePath = pathBuilder.media(
                    noteId: note.id.uuidString,
                    attachmentId: attachment.id.uuidString,
                    version: pathVersion
                )

                // Estimate size based on version
                let estimatedSize: Int64 = switch version {
                case .thumbnail:
                    min(attachment.fileSize / 10, 500_000) // ~50KB for thumbnails
                case .optimized:
                    attachment.fileSize / 2 // Half size for optimized
                case .original:
                    attachment.fileSize
                }

                return TransferTask(
                    fileType: version == .thumbnail ? .thumbnail : .media,
                    localPath: fileURL,
                    remotePath: remotePath,
                    size: estimatedSize,
                    priority: version == .thumbnail ? .high : .normal, // Prioritize thumbnails
                    metadata: [
                        "noteId": note.id.uuidString,
                        "attachmentId": attachment.id.uuidString,
                        "version": pathVersion.rawValue,
                        "originalFileName": attachment.originalFileName,
                    ]
                )
            }

            try await uploadFiles(tasks)
        }

        /// Upload backup data
        public func uploadBackup(_ data: Data, to path: String) async throws {
            let task = TransferTask(
                fileType: .backup,
                remotePath: path,
                data: data,
                size: Int64(data.count),
                priority: .critical,
                metadata: [
                    "timestamp": ISO8601DateFormatter().string(from: Date()),
                    "type": "full_backup",
                ]
            )

            try await uploadFiles([task])
        }

        /// Map Domain's MediaVersion to PathBuilder's PathMediaVersion
        private func mapFromDomainVersion(_ version: TeumCore.MediaVersion) -> PathMediaVersion {
            switch version {
            case .original:
                .original
            case .optimized:
                .optimized
            case .thumbnail:
                .thumbnail
            }
        }

        // MARK: - State Update Helpers

        /// Update transfer state and notify handler
        private func updateTransferState(_ isTransferring: Bool) {
            self.isTransferring = isTransferring
            stateHandler?(isTransferring)
        }

        /// Update transfer progress and notify handler
        private func updateTransferProgress(_ progress: TransferProgress?) {
            transferProgress = progress
            progressHandler?(progress)
        }

        /// Update aggregate progress and notify handler
        private func updateAggregateProgress(_ progress: AggregateProgress?) {
            aggregateProgress = progress
            aggregateProgressHandler?(progress)
        }
    }

#endif
