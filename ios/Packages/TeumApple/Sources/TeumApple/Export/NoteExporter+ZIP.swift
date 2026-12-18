import TeumCore
import Foundation
#if canImport(UIKit)
    import UIKit
#endif

// MARK: - ZIP Export and Media Handling

extension NoteExporter {
    // MARK: - ZIP Export

    func exportToZip(notes: [DayNote], includeStatistics: Bool) throws -> Data {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("export_\(UUID().uuidString)")

        do {
            // Create temp directory
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            defer {
                // Clean up temp directory
                try? FileManager.default.removeItem(at: tempDir)
            }

            // Export enhanced JSON with metadata
            let jsonData = try exportEnhanced(
                notes: notes,
                includeAudioMetadata: true,
                includeMediaMetadata: true,
                includeStatistics: includeStatistics
            )

            let jsonURL = tempDir.appendingPathComponent("notes.json")
            try jsonData.write(to: jsonURL)

            // Create directories and copy files
            try createDirectoriesAndCopyFiles(notes: notes, to: tempDir)

            // Create the ZIP archive
            let zipURL = tempDir.appendingPathComponent("export.zip")

            if let zipArchiver {
                try zipArchiver.createZipArchive(from: tempDir, to: zipURL)
            } else {
                try createZipArchive(from: tempDir, to: zipURL)
            }

            return try Data(contentsOf: zipURL)
        } catch {
            logger.error("Failed to create ZIP export: \(error)")
            throw ExportError.zipCreationFailed
        }
    }

    private func createDirectoriesAndCopyFiles(notes: [DayNote], to tempDir: URL) throws {
        // Create audio and media directories
        let audioDir = tempDir.appendingPathComponent("audio")
        let mediaDir = tempDir.appendingPathComponent("media")
        try FileManager.default.createDirectory(at: audioDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        // Copy audio files
        copyAudioFiles(from: notes, to: audioDir)

        // Copy media files
        copyMediaFiles(from: notes, to: mediaDir)
    }

    private func copyAudioFiles(from notes: [DayNote], to audioDir: URL) {
        // Use the audio directory from the metadata service if available, fallback to default
        let audioRecordingsDirectory = audioMetadataService.audioRecordingsDirectory
            ?? getAudioRecordingsDirectory()
        var audioFilesCopied = 0

        logger.info("Processing audio files for export")

        for note in notes {
            guard let audioIds = note.audioRecordingIds else { continue }

            // Load actual audio recordings from metadata service
            let recordings = audioMetadataService.loadRecordings(ids: audioIds)

            for recording in recordings {
                // Use the actual filename from metadata
                let sourceURL = audioRecordingsDirectory.appendingPathComponent(recording.fileName)
                let destURL = audioDir.appendingPathComponent(recording.fileName)

                if FileManager.default.fileExists(atPath: sourceURL.path) {
                    do {
                        try FileManager.default.copyItem(at: sourceURL, to: destURL)
                        audioFilesCopied += 1
                        logger.info("Copied audio file to ZIP: \(recording.fileName)")
                    } catch {
                        let msg = "Failed to copy audio file \(recording.fileName): \(error.localizedDescription)"
                        logger.info(msg)
                    }
                } else {
                    logger.debug("Audio file not found: \(recording.fileName)")
                    logger.debug("Expected at: \(sourceURL.path)")

                    // List available files for debugging
                    logAvailableAudioFiles(in: audioRecordingsDirectory)
                }
            }

            // Handle orphaned audio IDs (IDs without metadata)
            logOrphanedAudioIds(audioIds: audioIds, recordings: recordings)
        }

        logger.info("Copied \(audioFilesCopied) audio files to ZIP archive")
    }

    private func logAvailableAudioFiles(in directory: URL) {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ) else { return }

        logger.debug("Available files in audio directory:")
        for file in contents.prefix(10) { // Show first 10 files
            logger.debug(" - \(file.lastPathComponent)")
        }
    }

    private func logOrphanedAudioIds(audioIds: [UUID], recordings: [AudioRecording]) {
        let recordingIds = Set(recordings.map(\.id))
        let orphanedIds = audioIds.filter { !recordingIds.contains($0) }

        if !orphanedIds.isEmpty {
            logger.debug("Found \(orphanedIds.count) audio IDs without metadata")
            for audioId in orphanedIds {
                logger.debug(" - Orphaned ID: \(audioId.uuidString)")
            }
        }
    }

    private func copyMediaFiles(from notes: [DayNote], to mediaDir: URL) {
        var copiedCount = 0
        for note in notes {
            guard let mediaIds = note.mediaAttachmentIds else { continue }

            for mediaId in mediaIds where copyMediaFile(mediaId: mediaId, noteId: note.id, to: mediaDir) {
                copiedCount += 1
            }
        }
        logger.info("Copied \(copiedCount) media files to ZIP archive")
    }

    private func copyMediaFile(mediaId: UUID, noteId: UUID, to mediaDir: URL) -> Bool {
        #if canImport(UIKit)
            // First, try to get the MediaAttachment object for accurate filename
            if let mediaManager {
                // Get attachments for the note
                let attachments = mediaManager.getAttachments(for: noteId)
                if let attachment = attachments.first(where: { $0.id == mediaId }) {
                    // Try to get the file URL using the attachment
                    if let sourceURL = mediaManager.getMediaURL(for: attachment, version: .original) {
                        let destURL = mediaDir.appendingPathComponent(sourceURL.lastPathComponent)
                        do {
                            try FileManager.default.copyItem(at: sourceURL, to: destURL)
                            logger.info("Copied media file: \(sourceURL.lastPathComponent)")
                            return true
                        } catch {
                            logger.error("Failed to copy media file: \(error.localizedDescription)")
                        }
                    }
                }

                // Fallback: Use getMediaFilePath
                if let sourceURL = mediaManager.getMediaFilePath(for: mediaId) {
                    let destURL = mediaDir.appendingPathComponent(sourceURL.lastPathComponent)
                    do {
                        try FileManager.default.copyItem(at: sourceURL, to: destURL)
                        logger.info("Copied media file via fallback: \(sourceURL.lastPathComponent)")
                        return true
                    } catch {
                        logger.error("Failed to copy media file via fallback: \(error.localizedDescription)")
                    }
                }
            }
        #endif

        // Fallback: Try to find media files in standard locations
        return findAndCopyMediaFileByConvention(mediaId: mediaId, to: mediaDir)
    }

    private func findAndCopyMediaFileByConvention(mediaId: UUID, to mediaDir: URL) -> Bool {
        let docs = StorageLocation.documents()
        let originalDir = docs.appendingPathComponent("Media/Original")
        let optimizedDir = docs.appendingPathComponent("Media/Optimized")

        // Try different file extensions and naming conventions
        let possibleExtensions = ["jpg", "jpeg", "png", "heic", "mp4", "mov", "m4v"]
        let possibleDirs = [originalDir, optimizedDir]
        let possiblePrefixes = ["media_", ""]
        let possibleSuffixes = ["", "_original", "_optimized"]

        for dir in possibleDirs {
            for prefix in possiblePrefixes {
                for suffix in possibleSuffixes {
                    for ext in possibleExtensions {
                        let fileName = "\(prefix)\(mediaId.uuidString)\(suffix).\(ext)"
                        let sourceURL = dir.appendingPathComponent(fileName)

                        if FileManager.default.fileExists(atPath: sourceURL.path) {
                            let destURL = mediaDir.appendingPathComponent(fileName)
                            do {
                                try FileManager.default.copyItem(at: sourceURL, to: destURL)
                                logger.debug("Found and copied media file: \(fileName)")
                                return true
                            } catch {
                                logger.error("Failed to copy media file: \(error.localizedDescription)")
                            }
                        }
                    }
                }
            }
        }

        logger.debug("Could not find media file for ID: \(mediaId.uuidString)")
        return false
    }

    func createZipArchive(from sourceDir: URL, to zipURL: URL) throws {
        #if os(macOS)
            // Process is only available on macOS
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            task.arguments = ["-r", "-q", zipURL.path, "."]
            task.currentDirectoryURL = sourceDir

            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = pipe

            try task.run()
            task.waitUntilExit()

            if task.terminationStatus != 0 {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let error = String(data: data, encoding: .utf8) ?? "Unknown error"
                logger.error("Zip command failed: \(error)")
                throw ExportError.zipCreationFailed
            }
        #else
            // On iOS, we need to use a different approach
            // Since we can't use Process on iOS, we should rely on the zipArchiver
            // If zipArchiver is not available, throw an error
            logger.error("Direct zip creation not available on iOS. Please provide a ZipArchiver implementation.")
            throw ExportError.zipCreationFailed
        #endif
    }

    func getDocumentsDirectory() -> URL {
        StorageLocation.documents()
    }

    func getAudioRecordingsDirectory() -> URL {
        StorageLocation.recordings()
    }
}
