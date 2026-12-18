import AVFoundation
import TeumCore
// swiftlint:disable file_length
import Foundation
#if !os(iOS)
    import Foundation
#endif

// MARK: - ZIP Import Extension

extension NoteImporter {
    // swiftlint:disable:next function_body_length
    /// Parse ZIP archive containing notes and media
    func parseZipImport(_ data: Data) async throws -> ImportData {
        // Log only essential information
        let sizeStr = ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
        logger.debug("Starting ZIP import: \(sizeStr)")

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("import_\(UUID().uuidString)")
        let tempDirZip = FileManager.default.temporaryDirectory.appendingPathComponent("import_zip_\(UUID().uuidString)")

        do {
            // Ensure clean state: remove temp directory if it exists
            if FileManager.default.fileExists(atPath: tempDir.path) {
                try FileManager.default.removeItem(at: tempDir)
            }

            // Create temp directory
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            defer {
                // Clean up temp directory
                try? FileManager.default.removeItem(at: tempDir)
            }
            try FileManager.default.createDirectory(at: tempDirZip, withIntermediateDirectories: true)
            defer {
                // Clean up temp directory
                try? FileManager.default.removeItem(at: tempDirZip)
            }

            // Save ZIP data to temp file in background
            let zipURL = tempDirZip.appendingPathComponent("import.zip")
            try await Task.detached(priority: .userInitiated) {
                try data.write(to: zipURL)
            }.value
            logger.debug("Saved ZIP to temp file: \(zipURL.lastPathComponent)")

            // Extract ZIP archive in background to avoid blocking main thread
            logger.debug("Extracting ZIP archive...")
            try await Task.detached(priority: .userInitiated) { [self] in
                try extractZipArchive(from: zipURL, to: tempDir)
            }.value

            // List extracted files
            let extractedFiles = try FileManager.default.contentsOfDirectory(
                at: tempDir,
                includingPropertiesForKeys: nil
            )
            logger.debug("Extracted \(extractedFiles.count) items")

            // Read notes.json
            let jsonURL = tempDir.appendingPathComponent("notes.json")
            guard FileManager.default.fileExists(atPath: jsonURL.path) else {
                logger.error("notes.json not found in ZIP")
                let context = ImportErrorContext(
                    itemType: .zipArchive,
                    itemIdentifier: "import.zip",
                    itemDescription: "ZIP archive with \(extractedFiles.count) extracted items",
                    failureReason: "Required 'notes.json' file not found in ZIP archive",
                    recoverable: false,
                    suggestedAction: "Ensure the ZIP archive contains a 'notes.json' file at the root level"
                )
                throw TeumCore.ImportError.unsupportedFormat(context: context)
            }

            // Read JSON data in background
            let jsonData = try await Task.detached(priority: .userInitiated) {
                try Data(contentsOf: jsonURL)
            }.value
            let jsonSizeStr = ByteCountFormatter.string(fromByteCount: Int64(jsonData.count), countStyle: .file)
            logger.debug("Found notes.json: \(jsonSizeStr)")

            let importData = try await parseJSONImport(jsonData)
            logger.info("Successfully parsed \(importData.notes.count) notes from ZIP")

            // Process audio files
            try await processZipAudioFiles(tempDir: tempDir, jsonData: jsonData)

            // Process media files
            try await processZipMediaFiles(tempDir: tempDir, jsonData: jsonData)

            logger.debug("ZIP import parsing completed successfully")
            return importData
        } catch {
            // Preserve domain errors; wrap unknown in a readable error without crashing
            if let importError = error as? TeumCore.ImportError {
                logger.error("ZIP import failed: \(importError.localizedDescription)")
                throw importError
            }
            logger.error("ZIP import failed: \(error.localizedDescription)")
            let context = ImportErrorContext(
                itemType: .zipArchive,
                itemIdentifier: "import.zip",
                itemDescription: "ZIP archive",
                failureReason: error.localizedDescription,
                recoverable: false,
                suggestedAction: "Check that the ZIP file is not corrupted and can be extracted"
            )
            throw TeumCore.ImportError.fileNotReadable(context: context)
        }
    }

    // swiftlint:disable:next function_body_length
    private func processZipAudioFiles(tempDir: URL, jsonData: Data) async throws {
        let audioDir = tempDir.appendingPathComponent("audio")
        guard FileManager.default.fileExists(atPath: audioDir.path) else {
            logger.debug("No audio directory found in ZIP")
            return
        }

        let audioFiles = try FileManager.default.contentsOfDirectory(at: audioDir, includingPropertiesForKeys: nil)
        logger.debug("Found \(audioFiles.count) audio files to import")

        let audioRecordingsDir = getAudioRecordingsDirectory()

        // Ensure audio recordings directory exists
        do {
            try FileManager.default.createDirectory(at: audioRecordingsDir, withIntermediateDirectories: true)
        } catch {
            logger.error("Failed to create audio directory: \(error)")
            let context = ImportErrorContext(
                itemType: .audioFile,
                itemIdentifier: "audio_directory",
                itemDescription: "Audio recordings directory",
                failureReason: "Cannot create audio directory: \(error.localizedDescription)",
                recoverable: false,
                suggestedAction: "Check file system permissions and available disk space"
            )
            let errorMsg = "Cannot create audio directory: \(error.localizedDescription)"
            throw TeumCore.ImportError.fileSystemError(errorMsg, context: context)
        }

        // Load audio metadata from the imported JSON in background
        var audioMetadataMap: [String: AudioExportMetadata] = [:]
        if let enhancedRaw = await Task.detached(priority: .userInitiated) { [decoder] in
            try? decoder.decode(EnhancedExportData.self, from: jsonData)
        }.value {
            let enhancedData = enhancedRaw
            if let audioMetadata = enhancedData.audioMetadata {
                for metadata in audioMetadata {
                    audioMetadataMap[metadata.fileName] = metadata
                }
                logger.debug("Loaded metadata for \(audioMetadataMap.count) audio files")
            }
        }

        // Define allowed audio extensions
        let allowedAudioExtensions = ["m4a", "wav", "mp3", "aac", "caf"]
        var failedAudioImports: [String] = []

        for audioFile in audioFiles {
            let fileName = audioFile.lastPathComponent

            // Skip non-audio files
            guard allowedAudioExtensions.contains(audioFile.pathExtension.lowercased()) else {
                logger.debug("Skipping non-audio file: \(fileName)")
                continue
            }

            // Process audio file
            do {
                try await processIndividualAudioFile(
                    audioFile: audioFile,
                    fileName: fileName,
                    audioRecordingsDir: audioRecordingsDir,
                    audioMetadataMap: audioMetadataMap
                )
            } catch {
                logger.error("Failed to import audio file \(fileName): \(error)")
                failedAudioImports.append(fileName)
                continue
            }
        }

        // Report failed audio imports
        if !failedAudioImports.isEmpty {
            let fileList = failedAudioImports.joined(separator: ", ")
            logger.warning("Failed to import \(failedAudioImports.count) audio files: \(fileList)")
        }
    }

    private func processIndividualAudioFile(
        audioFile: URL,
        fileName: String,
        audioRecordingsDir: URL,
        audioMetadataMap: [String: AudioExportMetadata]
    ) async throws {
        // Sanitize filename
        let sanitizedFileName = try sanitizeAudioFileName(fileName)

        // Validate file size and readability
        try validateAudioFileAccess(audioFile: audioFile, fileName: fileName)

        // Validate audio content
        try await validateAudioContent(audioFile: audioFile, fileName: fileName)

        // Copy file to destination
        let destURL = audioRecordingsDir.appendingPathComponent(sanitizedFileName)
        if FileManager.default.fileExists(atPath: destURL.path) {
            try? FileManager.default.removeItem(at: destURL)
        }

        try await Task.detached(priority: .userInitiated) {
            try FileManager.default.copyItem(at: audioFile, to: destURL)
        }.value
        logger.debug("Imported audio file: \(sanitizedFileName)")

        // Save metadata if available
        if let metadata = audioMetadataMap[fileName] {
            try await saveAudioMetadata(
                metadata: metadata,
                fileName: fileName,
                sanitizedFileName: sanitizedFileName,
                destURL: destURL
            )
        } else {
            logger.debug("No metadata found for audio file: \(fileName)")
        }
    }

    private func sanitizeAudioFileName(_ fileName: String) throws -> String {
        let sanitizedFileName = fileName
            .replacingOccurrences(of: "../", with: "")
            .replacingOccurrences(of: "..", with: "")
            .replacingOccurrences(of: "/", with: "_")

        guard !sanitizedFileName.isEmpty else {
            logger.warning("Skipping audio with empty sanitized filename for original: \(fileName)")
            let context = ImportErrorContext(
                itemType: .audioFile,
                itemIdentifier: fileName,
                itemDescription: "Audio file with invalid filename",
                failureReason: "Filename becomes empty after sanitization",
                recoverable: false,
                suggestedAction: "Rename the audio file to use only alphanumeric characters"
            )
            throw TeumCore.ImportError.fileNotReadable(context: context)
        }

        return sanitizedFileName
    }

    private func validateAudioFileAccess(audioFile: URL, fileName: String) throws {
        // Check file size (100MB limit)
        if let attributes = try? FileManager.default.attributesOfItem(atPath: audioFile.path),
           let fileSize = attributes[.size] as? Int64,
           fileSize > 100_000_000
        {
            logger.warning("Audio file too large: \(fileName) (\(fileSize) bytes)")
            let fileSizeStr = ByteCountFormatter.string(
                fromByteCount: fileSize,
                countStyle: .file
            )
            let context = ImportErrorContext(
                itemType: .audioFile,
                itemIdentifier: fileName,
                itemDescription: "Audio file of size \(fileSizeStr)",
                failureReason: "File exceeds 100MB size limit",
                recoverable: true,
                suggestedAction: "Compress or split the audio file to be under 100MB"
            )
            throw TeumCore.ImportError.fileTooLarge(context: context)
        }

        // Validate file is readable
        guard FileManager.default.isReadableFile(atPath: audioFile.path) else {
            logger.warning("Audio file not readable: \(fileName)")
            let context = ImportErrorContext(
                itemType: .audioFile,
                itemIdentifier: fileName,
                itemDescription: "Audio file at \(audioFile.path)",
                failureReason: "File exists but cannot be read",
                recoverable: false,
                suggestedAction: "Check file permissions"
            )
            throw TeumCore.ImportError.fileNotReadable(context: context)
        }

        // Basic corruption check
        let handle = try FileHandle(forReadingFrom: audioFile)
        defer { try? handle.close() }

        let sampleData = handle.readData(ofLength: 1024)
        guard !sampleData.isEmpty else {
            logger.warning("Audio file appears to be empty: \(fileName)")
            let context = ImportErrorContext(
                itemType: .audioFile,
                itemIdentifier: fileName,
                itemDescription: "Audio file",
                failureReason: "File appears to be empty (0 bytes readable)",
                recoverable: false,
                suggestedAction: "Check that the audio file is not corrupted"
            )
            throw TeumCore.ImportError.audioProcessingFailed(context: context)
        }
    }

    private func validateAudioContent(audioFile: URL, fileName: String) async throws {
        let asset = AVURLAsset(url: audioFile)

        // Validate audio tracks
        var hasValidAudio = false
        do {
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            hasValidAudio = !tracks.isEmpty
        } catch {
            logger.debug("Failed to load audio tracks for \(fileName): \(error.localizedDescription)")
            hasValidAudio = false
        }

        guard hasValidAudio else {
            logger.debug("No valid audio tracks in file: \(fileName)")
            let context = ImportErrorContext(
                itemType: .audioFile,
                itemIdentifier: fileName,
                itemDescription: "Audio file",
                failureReason: "No valid audio tracks found in file",
                recoverable: false,
                suggestedAction: "Ensure the file contains valid audio data in a "
                    + "supported format (m4a, wav, mp3, aac, caf)"
            )
            throw TeumCore.ImportError.audioProcessingFailed(context: context)
        }

        // Validate duration
        var validDuration = false
        do {
            let duration = try await asset.load(.duration)
            let seconds = CMTimeGetSeconds(duration)
            validDuration = seconds.isFinite && seconds > 0
        } catch {
            logger.debug("Failed to load duration for \(fileName): \(error.localizedDescription)")
            validDuration = false
        }

        guard validDuration else {
            logger.debug("Invalid or missing duration for file: \(fileName)")
            let context = ImportErrorContext(
                itemType: .audioFile,
                itemIdentifier: fileName,
                itemDescription: "Audio file",
                failureReason: "Invalid or zero duration detected",
                recoverable: false,
                suggestedAction: "Check that the audio file is properly encoded and not corrupted"
            )
            throw TeumCore.ImportError.audioProcessingFailed(context: context)
        }
    }

    private func saveAudioMetadata(
        metadata: AudioExportMetadata,
        fileName: String,
        sanitizedFileName: String,
        destURL: URL
    ) async throws {
        // Validate UUIDs
        guard let recordingId = UUID(uuidString: metadata.id) else {
            logger.error("Invalid recording ID for \(fileName): \(metadata.id)")
            try? FileManager.default.removeItem(at: destURL)
            let context = ImportErrorContext(
                itemType: .audioFile,
                itemIdentifier: fileName,
                itemDescription: "Audio recording metadata",
                failureReason: "Invalid UUID for recording ID: '\(metadata.id)'",
                recoverable: true,
                suggestedAction: "Check that the export data contains valid UUIDs"
            )
            throw TeumCore.ImportError.metadataCorrupted(context: context)
        }

        guard let noteId = UUID(uuidString: metadata.noteId) else {
            logger.error("Invalid note ID for \(fileName): \(metadata.noteId)")
            try? FileManager.default.removeItem(at: destURL)
            let context = ImportErrorContext(
                itemType: .audioFile,
                itemIdentifier: fileName,
                itemDescription: "Audio recording metadata",
                failureReason: "Invalid UUID for note ID: '\(metadata.noteId)'",
                recoverable: true,
                suggestedAction: "Check that the export data contains valid note references"
            )
            throw TeumCore.ImportError.metadataCorrupted(context: context)
        }

        let audioRecording = AudioRecording(
            id: recordingId,
            noteId: noteId,
            fileName: sanitizedFileName,
            duration: metadata.duration,
            fileSize: metadata.fileSize,
            createdAt: metadata.createdAt,
            transcription: metadata.transcription,
            transcriptionLanguage: nil // Not available in export metadata
        )

        // CRITICAL: Save audio metadata to UserDefaults via AudioMetadataService
        if let audioMetadataService {
            audioMetadataService.saveRecording(audioRecording)
            let msg = "✅ Saved audio recording metadata: \(recordingId.uuidString) "
                + "for note: \(noteId.uuidString)"
            logger.debug(msg)
        } else {
            logger.error("❌ AudioMetadataService not available - audio metadata will not be saved!")
            logger.error("Audio file copied but app won't recognize it without metadata")
        }
    }

    // swiftlint:disable:next function_body_length
    private func processZipMediaFiles(tempDir: URL, jsonData: Data) async throws {
        let mediaDir = tempDir.appendingPathComponent("media")
        guard FileManager.default.fileExists(atPath: mediaDir.path) else {
            logger.debug("No media directory found in ZIP")
            return
        }

        let mediaFiles = try FileManager.default.contentsOfDirectory(at: mediaDir, includingPropertiesForKeys: nil)
        let documentsDir = getDocumentsDirectory()
        let mediaOriginalDir = documentsDir.appendingPathComponent("Media/Original")

        // Create Media/Original directory if it doesn't exist
        try? FileManager.default.createDirectory(
            at: mediaOriginalDir,
            withIntermediateDirectories: true,
            attributes: nil
        )

        // Load media metadata from the imported JSON
        var mediaMetadataMap: [String: MediaExportMetadata] = [:]
        if let enhancedRaw = try? decoder.decode(EnhancedExportData.self, from: jsonData) {
            let enhancedData = enhancedRaw
            if let mediaMetadata = enhancedData.mediaMetadata {
                for metadata in mediaMetadata {
                    mediaMetadataMap[metadata.fileName] = metadata
                }
                logger.debug("Loaded metadata for \(mediaMetadataMap.count) media files")
            }
        }

        for mediaFile in mediaFiles {
            let fileName = mediaFile.lastPathComponent
            let destURL = mediaOriginalDir.appendingPathComponent(fileName)

            // Remove existing file if it exists
            try? FileManager.default.removeItem(at: destURL)

            // Copy the file in background
            try? await Task.detached(priority: .userInitiated) {
                try FileManager.default.copyItem(at: mediaFile, to: destURL)
            }.value
            logger.debug("Imported media file: \(fileName)")

            // Recreate MediaAttachment metadata if we have it
            if let metadata = mediaMetadataMap[fileName],
               let mediaId = UUID(uuidString: metadata.id),
               let noteId = UUID(uuidString: metadata.noteId)
            {
                // Determine media type from provided metadata
                let mediaType: MediaAttachment.MediaType = {
                    if let typeString = metadata.type,
                       let mediaTypeEnum = MediaAttachment.MediaType(rawValue: typeString)
                    {
                        return mediaTypeEnum
                    }
                    return metadata.mimeType.hasPrefix("video/") ? .video : .image
                }()

                let attachment = MediaAttachment(
                    id: mediaId,
                    noteId: noteId,
                    type: mediaType,
                    originalFileName: metadata.fileName,
                    thumbnailFileName: metadata.thumbnailFileName,
                    optimizedFileName: metadata.optimizedFileName,
                    fileSize: metadata.fileSize,
                    width: metadata.width,
                    height: metadata.height,
                    duration: metadata.duration,
                    createdAt: metadata.createdAt
                )

                // Store in MediaManager if available
                #if canImport(UIKit)
                    if let mediaManager {
                        // Add the attachment to MediaManager so it knows about the imported file
                        DispatchQueue.main.async {
                            mediaManager.addMediaAttachment(attachment)
                        }

                        logger.debug("Added media attachment to MediaManager: \(mediaId.uuidString)")
                    }
                #endif
                logger.debug("Recreated metadata for media attachment: \(mediaId.uuidString)")
            } else {
                logger.debug("No metadata found for media file: \(fileName)")
            }
        }

        // Save MediaManager attachments after importing all media
        #if canImport(UIKit)
            if let mediaManager {
                DispatchQueue.main.async { [weak mediaManager] in
                    mediaManager?.saveMediaAttachments()
                }
            }
        #endif
    }

    /// Extract ZIP archive to directory
    private func extractZipArchive(from zipURL: URL, to destDir: URL) throws {
        if let zipArchiver {
            try zipArchiver.extractZipArchive(from: zipURL, to: destDir)
        } else {
            // Fallback to system unzip command when no zipArchiver is provided
            #if os(iOS)
                // Process is not available on iOS, so throw an error
                let context = ImportErrorContext(
                    itemType: .zipArchive,
                    itemIdentifier: zipURL.lastPathComponent,
                    itemDescription: "ZIP archive extraction",
                    failureReason: "ZIP extraction not supported without zipArchiver on iOS",
                    recoverable: false,
                    suggestedAction: "This operation requires a zipArchiver to be configured"
                )
                throw TeumCore.ImportError.fileNotReadable(context: context)
            #else
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
                process.currentDirectoryURL = destDir
                process.arguments = ["-o", "-q", zipURL.path]

                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe

                try process.run()
                process.waitUntilExit()

                if process.terminationStatus != 0 {
                    let context = ImportErrorContext(
                        itemType: .zipArchive,
                        itemIdentifier: zipURL.lastPathComponent,
                        itemDescription: "ZIP archive extraction",
                        failureReason: "unzip command failed with exit code \(process.terminationStatus)",
                        recoverable: false,
                        suggestedAction: "Check that the ZIP file is valid and not corrupted"
                    )
                    throw TeumCore.ImportError.fileNotReadable(context: context)
                }
            #endif
        }
    }

    /// Get documents directory
    func getDocumentsDirectory() -> URL {
        StorageLocation.documents()
    }

    /// Get audio recordings directory from shared container
    func getAudioRecordingsDirectory() -> URL {
        StorageLocation.recordings()
    }
}
