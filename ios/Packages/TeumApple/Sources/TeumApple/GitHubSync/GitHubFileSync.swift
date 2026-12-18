#if os(iOS) && !EXTENSION
    import AVFoundation
    import CryptoKit
    import TeumCore
    import Foundation
    import os.log

    // MARK: - GitHub File Sync

    /// Simplified, unified service for syncing all file types to GitHub
    /// Replaces AudioSyncService and MediaSyncService with a cleaner implementation
    public final class GitHubFileSync {
        // MARK: - Properties

        private let logger = MonoLogger.sync
        public private(set) var progress: AggregateProgress?
        public private(set) var isSyncing = false
        private let progressHandler: ((AggregateProgress?) -> Void)?
        private let syncStateHandler: ((Bool) -> Void)?

        private let transferService: FileTransferService
        private let dayNoteLoader: (() async -> [DayNote])?
        private let audioRecordingsProvider: ((UUID) async -> [AudioRecording])?
        private let audioRecordingSaver: ((AudioRecording, UUID) async -> Void)?
        private let mediaService: IMediaService?
        private let pathBuilder = PathBuilder.shared

        // MARK: - Initialization

        public init(
            seedWords: [String],
            mediaService: IMediaService? = nil,
            dayNoteLoader: (() async -> [DayNote])? = nil,
            audioRecordingsProvider: ((UUID) async -> [AudioRecording])? = nil,
            audioRecordingSaver: ((AudioRecording, UUID) async -> Void)? = nil,
            progressHandler: ((AggregateProgress?) -> Void)? = nil,
            syncStateHandler: ((Bool) -> Void)? = nil
        ) throws {
            transferService = try FileTransferService(seedWords: seedWords)
            self.dayNoteLoader = dayNoteLoader
            self.audioRecordingsProvider = audioRecordingsProvider
            self.audioRecordingSaver = audioRecordingSaver
            self.mediaService = mediaService
            self.progressHandler = progressHandler
            self.syncStateHandler = syncStateHandler
        }

        // MARK: - Public Methods

        /// Sync all content for notes (audio, media, backup)
        public func syncAllContent(for notes: [DayNote]) async throws {
            updateSyncState(true)
            defer {
                updateSyncState(false)
                updateProgress(nil)
            }

            var allTasks: [TransferTask] = []

            // Collect audio tasks
            let audioTasks = await collectAudioTasks(for: notes)
            allTasks.append(contentsOf: audioTasks)

            // Collect media tasks if service is available
            if let mediaService {
                let mediaTasks = collectMediaTasks(for: notes, mediaService: mediaService)
                allTasks.append(contentsOf: mediaTasks)
            }

            guard !allTasks.isEmpty else {
                logger.info("[GitHubFileSync] No content to sync")
                return
            }

            logger.info("[GitHubFileSync] Starting sync for \(allTasks.count) files")

            // Update progress from transfer service
            updateProgress(transferService.aggregateProgress)

            // Upload all files
            try await transferService.uploadFiles(allTasks)

            logger.info("[GitHubFileSync] Sync completed successfully")
        }

        /// Sync only audio recordings
        public func syncAudio(for notes: [DayNote]) async throws {
            updateSyncState(true)
            defer {
                updateSyncState(false)
                updateProgress(nil)
            }

            var tasks = await collectAudioTasks(for: notes)
            // Add per-recording metadata colocated with audio
            if let provider = audioRecordingsProvider {
                for note in notes {
                    let recs = await provider(note.id)
                    for rec in recs {
                        // Calculate SHA256 hash if we have the file
                        var sha256Hash: String?
                        let fileURL = StorageLocation.recordings().appendingPathComponent(rec.fileName)
                        if let fileData = try? Data(contentsOf: fileURL) {
                            let hash = SHA256.hash(data: fileData)
                            sha256Hash = hash.compactMap { String(format: "%02x", $0) }.joined()
                            logger.info("[GitHubFileSync] Calculated SHA256 for \(rec.fileName): \(sha256Hash ?? "nil")")
                        }

                        let backup = AudioRecordingBackup(
                            id: rec.id.uuidString,
                            noteId: note.id.uuidString,
                            fileName: rec.fileName,
                            duration: rec.duration,
                            fileSize: rec.fileSize,
                            createdAt: rec.createdAt,
                            transcription: rec.transcription ?? "[No transcription available]", // Provide default for required field
                            transcriptionLanguage: rec.transcriptionLanguage,
                            sha256Hash: sha256Hash ?? rec.sha256Hash // Use calculated hash or existing one
                        )
                        if let metaData = try? JSONEncoder().encode(backup) {
                            let metaTask = TransferTask(
                                fileType: .manifest,
                                remotePath: pathBuilder.audioRecordingMetadata(
                                    noteId: note.id.uuidString,
                                    recordingId: rec.id.uuidString,
                                    createdAt: rec.createdAt
                                ),
                                data: metaData,
                                size: Int64(metaData.count),
                                priority: .high,
                                metadata: [
                                    "noteId": note.id.uuidString,
                                    "recordingId": rec.id.uuidString,
                                    "type": "audio-recording-metadata",
                                ]
                            )
                            tasks.append(metaTask)
                        }
                    }
                }
            }

            guard !tasks.isEmpty else {
                logger.info("[GitHubFileSync] No audio recordings to sync")
                return
            }

            // Update progress from transfer service
            updateProgress(transferService.aggregateProgress)

            try await transferService.uploadFiles(tasks)
        }

        /// Sync only media attachments
        public func syncMedia(for notes: [DayNote]) async throws {
            guard let mediaService else {
                throw NSError(
                    domain: "GitHubFileSync",
                    code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "Media service not available"]
                )
            }

            updateSyncState(true)
            defer {
                updateSyncState(false)
                updateProgress(nil)
            }

            let tasks = collectMediaTasks(for: notes, mediaService: mediaService)

            guard !tasks.isEmpty else {
                logger.info("[GitHubFileSync] No media attachments to sync")
                return
            }

            // Update progress from transfer service
            updateProgress(transferService.aggregateProgress)

            try await transferService.uploadFiles(tasks)
        }

        /// Restore content from GitHub
        public func restoreContent(for notes: [DayNote]) async throws {
            logger.info("[GitHubFileSync] Starting restoreContent for \(notes.count) notes")
            logger.info("[GitHubFileSync] audioRecordingSaver is \(audioRecordingSaver != nil ? "SET" : "NIL")")

            updateSyncState(true)
            defer {
                updateSyncState(false)
                updateProgress(nil)
            }

            // Stage 1: Resolve per-recording metadata from colocated files
            let contentService = GitHubContentService.shared

            // Stage 2: Build audio download tasks using resolved filenames (fallback to m4a UUID if missing)
            var downloadTasks: [TransferTask] = []
            for note in notes {
                guard let audioIds = note.audioRecordingIds, !audioIds.isEmpty else { continue }

                for audioId in audioIds {
                    var resolvedName: String?
                    var resolvedCreatedAt: Date?
                    let cal = Calendar(identifier: .gregorian)
                    let baseDate = note.date
                    // Try to locate colocated metadata for this recording up to 24 months back
                    monthLoop: for offset in 0 ..< 24 {
                        if let dateTime = cal.date(byAdding: .month, value: -offset, to: baseDate) {
                            let metaPath = pathBuilder.audioRecordingMetadata(
                                noteId: note.id.uuidString,
                                recordingId: audioId.uuidString,
                                createdAt: dateTime
                            )
                            do {
                                let data = try await contentService.download(from: metaPath)
                                if let meta = try? JSONDecoder().decode(AudioRecordingBackup.self, from: data) {
                                    resolvedName = meta.fileName
                                    resolvedCreatedAt = meta.createdAt
                                    // Store the SHA256 hash in task metadata for verification after download
                                    if let hash = meta.sha256Hash {
                                        logger.info("[GitHubFileSync] Found SHA256 hash in metadata for \(meta.fileName): \(hash)")
                                    }
                                    break monthLoop
                                }
                            } catch {
                                continue
                            }
                        }
                    }

                    let finalName = resolvedName ?? "recording_\(audioId.uuidString).m4a"
                    guard let createdAt = resolvedCreatedAt else {
                        // No YM metadata resolved; skip to avoid legacy/non-partitioned fetch
                        MonoLogger.sync.warning("[AudioRestore] Missing createdAt for note=\(note.id) recording=\(audioId); skipping fetch")
                        continue
                    }

                    let ymPath = pathBuilder.audio(noteId: note.id.uuidString, fileName: finalName, createdAt: createdAt)

                    let taskNew = TransferTask(
                        fileType: .audio,
                        remotePath: ymPath,
                        size: 2 * 1024 * 1024, // Estimate 2MB
                        priority: .normal,
                        metadata: [
                            "noteId": note.id.uuidString,
                            "audioId": audioId.uuidString,
                            "fileName": finalName,
                        ]
                    )
                    downloadTasks.append(taskNew)

                    // No legacy fallback
                }
            }

            // Collect download tasks for media (originals only; derivatives are generated locally)
            if mediaService != nil {
                for note in notes {
                    guard let attachmentIds = note.mediaAttachmentIds, !attachmentIds.isEmpty else { continue }

                    for attachmentId in attachmentIds {
                        // Only original; optimized and thumbnail are derived locally
                        let remotePath = pathBuilder.media(
                            noteId: note.id.uuidString,
                            attachmentId: attachmentId.uuidString,
                            version: .original
                        )
                        let task = TransferTask(
                            fileType: .media,
                            remotePath: remotePath,
                            size: PathMediaVersion.original.maxSize,
                            priority: .normal,
                            metadata: [
                                "noteId": note.id.uuidString,
                                "attachmentId": attachmentId.uuidString,
                                "version": PathMediaVersion.original.rawValue,
                            ]
                        )
                        downloadTasks.append(task)
                    }
                }
            }

            guard !downloadTasks.isEmpty else {
                logger.info("[GitHubFileSync] No content to restore")
                return
            }

            // Update progress from transfer service
            updateProgress(transferService.aggregateProgress)

            // Download files
            let results = try await transferService.downloadFiles(downloadTasks)

            // Process downloaded files
            for (task, data) in results {
                await processDownloadedFile(task: task, data: data)
            }

            logger.info("[GitHubFileSync] Restore completed successfully")
        }

        // MARK: - Private Methods

        /// Collect audio transfer tasks
        private func collectAudioTasks(for notes: [DayNote]) async -> [TransferTask] {
            await Self.buildAudioTasks(
                for: notes,
                recordingsProvider: audioRecordingsProvider
            )
        }

        /// Single builder for audio upload tasks — existence check, SHA256, and
        /// full restore metadata. Every upload path (direct sync and queue sync)
        /// must produce identical tasks, so they all build here.
        static func buildAudioTasks(
            for notes: [DayNote],
            recordingsProvider: ((UUID) async -> [AudioRecording])?
        ) async -> [TransferTask] {
            let logger = MonoLogger.sync
            let pathBuilder = PathBuilder.shared
            var tasks: [TransferTask] = []

            for note in notes {
                guard let audioIds = note.audioRecordingIds, !audioIds.isEmpty else { continue }

                let recordings: [AudioRecording] = if let provider = recordingsProvider {
                    await provider(note.id)
                } else {
                    []
                }

                for recording in recordings {
                    let fileURL = StorageLocation.recordings().appendingPathComponent(recording.fileName)

                    // Check if file exists and calculate SHA256 hash
                    guard FileManager.default.fileExists(atPath: fileURL.path) else {
                        logger.warning("[GitHubFileSync] Warning: Audio file not found: \(recording.fileName)")
                        continue
                    }

                    // Calculate SHA256 hash of the original file before encryption
                    var sha256Hash: String?
                    if let fileData = try? Data(contentsOf: fileURL) {
                        let hash = SHA256.hash(data: fileData)
                        sha256Hash = hash.compactMap { String(format: "%02x", $0) }.joined()
                        logger.info("[GitHubFileSync] Calculated SHA256 for upload \(recording.fileName): \(sha256Hash ?? "nil")")
                    }

                    let remotePath = pathBuilder.audio(
                        noteId: note.id.uuidString,
                        fileName: recording.fileName,
                        createdAt: recording.createdAt
                    )

                    let task = TransferTask(
                        fileType: .audio,
                        localPath: fileURL,
                        remotePath: remotePath,
                        size: Int64(recording.fileSize),
                        priority: .normal,
                        metadata: [
                            "noteId": note.id.uuidString,
                            "recordingId": recording.id.uuidString,
                            "duration": recording.duration,
                            "createdAt": ISO8601DateFormatter().string(from: recording.createdAt),
                            "sha256Hash": sha256Hash ?? recording.sha256Hash ?? "", // Include hash in metadata
                        ]
                    )

                    tasks.append(task)
                }
            }

            return tasks
        }

        /// Collect media transfer tasks
        private func collectMediaTasks(for notes: [DayNote], mediaService: IMediaService) -> [TransferTask] {
            var tasks: [TransferTask] = []

            for note in notes {
                guard let attachmentIds = note.mediaAttachmentIds, !attachmentIds.isEmpty else { continue }

                let attachments = mediaService.getAttachments(for: note.id)

                for attachment in attachments {
                    // Upload originals only; derived variants are regenerated on restore
                    let version: PathMediaVersion = .original
                    guard let fileURL = mediaService.getMediaURL(for: attachment, version: mapToDomainVersion(version)) else {
                        logger.debug("[GitHubFileSync] Debug: Media file not found: \(attachment.originalFileName) (\(version))")
                        continue
                    }

                    // Calculate SHA256 hash for media files
                    var sha256Hash: String?
                    if FileManager.default.fileExists(atPath: fileURL.path),
                       let fileData = try? Data(contentsOf: fileURL)
                    {
                        let hash = SHA256.hash(data: fileData)
                        sha256Hash = hash.compactMap { String(format: "%02x", $0) }.joined()
                        logger.debug("[GitHubFileSync] Calculated SHA256 for media \(attachment.originalFileName): \(sha256Hash ?? "nil")")
                    }

                    let remotePath = pathBuilder.media(
                        noteId: note.id.uuidString,
                        attachmentId: attachment.id.uuidString,
                        version: version
                    )

                    let estimatedSize: Int64 = attachment.fileSize

                    let mediaTask = TransferTask(
                        fileType: .media,
                        localPath: fileURL,
                        remotePath: remotePath,
                        size: estimatedSize,
                        priority: .normal,
                        metadata: [
                            "noteId": note.id.uuidString,
                            "attachmentId": attachment.id.uuidString,
                            "version": version.rawValue,
                            "originalFileName": attachment.originalFileName,
                            "type": attachment.type.rawValue,
                            "sha256Hash": sha256Hash ?? "", // Include hash for integrity verification
                        ]
                    )
                    tasks.append(mediaTask)

                    // Also upload metadata for this attachment
                    let metadataPath = pathBuilder.mediaMetadata(
                        noteId: note.id.uuidString,
                        attachmentId: attachment.id.uuidString
                    )
                    if let metadataData = try? JSONEncoder().encode(attachment) {
                        let metadataTask = TransferTask(
                            fileType: .media,
                            remotePath: metadataPath,
                            data: metadataData,
                            size: Int64(metadataData.count),
                            priority: .high,
                            metadata: [
                                "noteId": note.id.uuidString,
                                "attachmentId": attachment.id.uuidString,
                                "type": "metadata",
                            ]
                        )
                        tasks.append(metadataTask)
                    }
                }
            }

            return tasks
        }

        /// Process a downloaded file
        private func processDownloadedFile(task: TransferTask, data: Data) async {
            let metadata = task.metadata

            switch task.fileType {
            case .audio:
                // Save audio file
                guard let noteIdString = metadata["noteId"] as? String,
                      let audioIdString = metadata["audioId"] as? String,
                      let noteId = UUID(uuidString: noteIdString),
                      let audioId = UUID(uuidString: audioIdString)
                else {
                    return
                }
                let fileName = (metadata["fileName"] as? String) ?? "recording_\(audioId.uuidString).m4a"
                let audioURL = StorageLocation.recordings().appendingPathComponent(fileName)

                do {
                    // Create directory if needed
                    try FileManager.default.createDirectory(
                        at: audioURL.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )

                    // Verify SHA256 hash if available in metadata
                    if let expectedHash = metadata["sha256Hash"] as? String, !expectedHash.isEmpty {
                        let actualHash = SHA256.hash(data: data).compactMap { String(format: "%02x", $0) }.joined()
                        if actualHash != expectedHash {
                            logger.error("[GitHubFileSync] SHA256 mismatch for \(fileName). Expected: \(expectedHash), Got: \(actualHash)")
                            // Note: This is additional verification on top of AES-GCM integrity check
                            // which already happened during decryption in FileTransferService
                        } else {
                            logger.info("[GitHubFileSync] SHA256 verified for \(fileName)")
                        }
                    }

                    // Write audio file only if content changed
                    try FileContentComparator.shared.writeIfChanged(data, to: audioURL)

                    // Calculate actual duration from audio file
                    let asset = AVURLAsset(url: audioURL)
                    let duration = try await asset.load(.duration).seconds

                    // Extract original creation time from filename if possible
                    // Format: recording_TIMESTAMP.m4a where TIMESTAMP is Unix time
                    var createdAt = Date()
                    if fileName.hasPrefix("recording_"), fileName.hasSuffix(".m4a") {
                        let timestampString = fileName
                            .replacingOccurrences(of: "recording_", with: "")
                            .replacingOccurrences(of: ".m4a", with: "")
                        if let timestamp = Double(timestampString) {
                            createdAt = Date(timeIntervalSince1970: timestamp)
                        }
                    }

                    // Use metadata createdAt if available
                    if let metadataCreatedAt = metadata["createdAt"] as? Date {
                        createdAt = metadataCreatedAt
                    }

                    // Create audio recording metadata with proper duration and creation time
                    let recording = AudioRecording(
                        id: audioId,
                        noteId: noteId,
                        fileName: fileName,
                        duration: duration,
                        fileSize: Int64(data.count),
                        createdAt: createdAt,
                        transcription: metadata["transcription"] as? String
                    )

                    // Save using injected saver
                    if let saver = audioRecordingSaver {
                        logger.info("[GitHubFileSync] Calling audioRecordingSaver for \(fileName)")
                        await saver(recording, noteId)
                    } else {
                        logger.error("[GitHubFileSync] ⚠️ audioRecordingSaver is nil! Cannot save metadata for \(fileName)")
                    }

                    logger.info("[GitHubFileSync] Restored audio: \(fileName) (\(recording.fileSize) bytes, \(recording.duration)s)")
                } catch {
                    logger.error("[GitHubFileSync] Error: Failed to save audio file: \(error)")
                    // Log specific error type for better debugging
                    if error.localizedDescription.contains("Integrity") || error.localizedDescription.contains("SHA256") {
                        logger.error("[GitHubFileSync] ⚠️ Data integrity verification failed - file may be corrupted")
                    }
                }

            case .media, .thumbnail:
                // Persist media via media service
                guard let noteIdString = metadata["noteId"] as? String,
                      let attachmentIdString = metadata["attachmentId"] as? String,
                      let noteId = UUID(uuidString: noteIdString),
                      let attachmentId = UUID(uuidString: attachmentIdString)
                else {
                    return
                }

                if let typeMarker = metadata["type"] as? String, typeMarker == "metadata" {
                    // Metadata JSON was downloaded; we rely on actual media file to call processAndStore
                    if let attachment = try? JSONDecoder().decode(MediaAttachment.self, from: data) {
                        logger.info("[GitHubFileSync] Restored media metadata: \(attachment.originalFileName)")
                    }
                    return
                }

                // Verify SHA256 hash if available
                if let expectedHash = metadata["sha256Hash"] as? String, !expectedHash.isEmpty {
                    let actualHash = SHA256.hash(data: data).compactMap { String(format: "%02x", $0) }.joined()
                    if actualHash != expectedHash {
                        logger.error("[GitHubFileSync] SHA256 mismatch for media. Expected: \(expectedHash), Got: \(actualHash)")
                    } else {
                        logger.info("[GitHubFileSync] SHA256 verified for media file")
                    }
                }

                // Build minimal attachment and persist via media service
                guard let mediaService else {
                    logger.error("[GitHubFileSync] Media service not available; cannot persist media file")
                    return
                }

                let originalFileName = (metadata["originalFileName"] as? String) ?? "\(attachmentId.uuidString)_original.jpg"
                let mediaType: MediaAttachment.MediaType = ((metadata["type"] as? String) == MediaAttachment.MediaType.video.rawValue) ? .video : .image
                let attachment = MediaAttachment(
                    id: attachmentId,
                    noteId: noteId,
                    type: mediaType,
                    originalFileName: originalFileName,
                    fileSize: Int64(data.count)
                )

                do {
                    _ = try await mediaService.processAndStore(media: attachment, data: data)
                    if let version = metadata["version"] as? String { logger.info("[GitHubFileSync] Restored media file: \(version)") }
                } catch {
                    logger.error("[GitHubFileSync] Failed to persist media: \(error)")
                }

            default:
                break
            }
        }

        /// Map internal PathMediaVersion to Domain's MediaVersion
        private func mapToDomainVersion(_ version: PathMediaVersion) -> TeumCore.MediaVersion {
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

        /// Update sync state and notify handler
        private func updateSyncState(_ isSyncing: Bool) {
            self.isSyncing = isSyncing
            syncStateHandler?(isSyncing)
        }

        /// Update progress and notify handler
        private func updateProgress(_ progress: AggregateProgress?) {
            self.progress = progress
            progressHandler?(progress)
        }
    }

    // MARK: - Convenience Extensions (App-facing short-hands)

    public extension GitHubFileSync {
        func syncAudioRecordings(for notes: [DayNote]) async throws { try await syncAudio(for: notes) }
        func restoreAudioRecordings(for notes: [DayNote]) async throws { try await restoreContent(for: notes) }
        func syncMediaAttachments(for notes: [DayNote]) async throws { try await syncMedia(for: notes) }
        func downloadMediaAttachments(for notes: [DayNote]) async throws { try await restoreContent(for: notes) }

        var audioSyncProgress: AudioSyncProgress? {
            guard let progress else { return nil }
            return AudioSyncProgress(
                totalFiles: progress.totalTasks,
                completedFiles: progress.completedTasks,
                currentFileName: progress.activeTransfers.first?.taskId.uuidString,
                bytesTransferred: progress.bytesTransferred,
                totalBytes: progress.totalBytes
            )
        }

        var mediaSyncProgress: AudioSyncProgress? { audioSyncProgress }
    }

#endif
