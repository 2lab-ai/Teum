import CoreData
import TeumCore
import Foundation
#if canImport(UIKit)
    import UIKit
#endif

// MARK: - Metadata Extraction

extension NoteExporter {
    // MARK: - Audio Metadata

    func extractAudioMetadata(from notes: [DayNote]) -> [AudioExportMetadata]? {
        var metadata: [AudioExportMetadata] = []

        for note in notes {
            guard let audioIds = note.audioRecordingIds else { continue }

            let recordings = audioMetadataService.loadRecordings(ids: audioIds)
            for recording in recordings {
                metadata.append(AudioExportMetadata(
                    id: recording.id.uuidString,
                    noteId: note.id.uuidString,
                    fileName: recording.fileName,
                    duration: recording.duration,
                    fileSize: recording.fileSize,
                    createdAt: recording.createdAt,
                    transcription: recording.transcription,
                    transcriptionLanguage: nil // AudioRecording doesn't track language
                ))
            }
        }

        return metadata.isEmpty ? nil : metadata
    }

    // MARK: - Media Metadata

    func extractMediaMetadata(from notes: [DayNote]) -> [MediaExportMetadata]? {
        var metadata: [MediaExportMetadata] = []

        for note in notes {
            guard let mediaIds = note.mediaAttachmentIds else { continue }

            for mediaId in mediaIds {
                let mediaMetadata = extractSingleMediaMetadata(
                    mediaId: mediaId,
                    noteId: note.id
                )
                metadata.append(mediaMetadata)
            }
        }

        return metadata.isEmpty ? nil : metadata
    }

    private func extractSingleMediaMetadata(mediaId: UUID, noteId: UUID) -> MediaExportMetadata {
        #if canImport(UIKit)
            // Prefer rich metadata from MediaManager if available (iOS)
            if let mediaManager,
               let attachment = mediaManager.mediaAttachments[mediaId] as? MediaAttachment
            {
                return createMediaMetadataFromAttachment(
                    attachment: attachment,
                    mediaId: mediaId,
                    noteId: noteId
                )
            } else {
                return createMediaMetadataFromFilesystem(
                    mediaId: mediaId,
                    noteId: noteId,
                    mediaManager: mediaManager
                )
            }
        #else
            // macOS: use filesystem fallback only
            return createMediaMetadataFromFilesystemMacOS(
                mediaId: mediaId,
                noteId: noteId
            )
        #endif
    }

    #if canImport(UIKit)
        private func createMediaMetadataFromAttachment(
            attachment: MediaAttachment,
            mediaId: UUID,
            noteId: UUID
        ) -> MediaExportMetadata {
            let mimeType = switch attachment.type {
            case .image: "image/jpeg"
            case .video: "video/mp4"
            }

            return MediaExportMetadata(
                id: mediaId.uuidString,
                noteId: noteId.uuidString,
                fileName: attachment.originalFileName,
                mimeType: mimeType,
                fileSize: attachment.fileSize,
                createdAt: attachment.createdAt,
                type: attachment.type.rawValue,
                width: attachment.width,
                height: attachment.height,
                duration: attachment.duration,
                thumbnailFileName: attachment.thumbnailFileName,
                optimizedFileName: attachment.optimizedFileName
            )
        }

        private func createMediaMetadataFromFilesystem(
            mediaId: UUID,
            noteId: UUID,
            mediaManager: IMediaManager?
        ) -> MediaExportMetadata {
            var fileName = "media_\(mediaId.uuidString)"
            var mimeType = "application/octet-stream"
            var fileSize: Int64 = 0
            var createdAt = Date()

            if let mediaManager,
               let fileURL = mediaManager.getMediaFilePath(for: mediaId)
            {
                fileName = fileURL.lastPathComponent
                mimeType = mimeTypeForExtension(fileURL.pathExtension.lowercased())

                if let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path) {
                    if let size = attributes[.size] as? Int64 { fileSize = size }
                    if let ctime = attributes[.creationDate] as? Date { createdAt = ctime }
                }
            }

            return MediaExportMetadata(
                id: mediaId.uuidString,
                noteId: noteId.uuidString,
                fileName: fileName,
                mimeType: mimeType,
                fileSize: fileSize,
                createdAt: createdAt,
                type: nil,
                width: nil,
                height: nil,
                duration: nil,
                thumbnailFileName: nil,
                optimizedFileName: nil
            )
        }
    #endif

    private func createMediaMetadataFromFilesystemMacOS(
        mediaId: UUID,
        noteId: UUID
    ) -> MediaExportMetadata {
        var fileName = "media_\(mediaId.uuidString)"
        var mimeType = "application/octet-stream"
        var fileSize: Int64 = 0
        var createdAt = Date()

        let docs = StorageLocation.documents()
        let originalDir = docs.appendingPathComponent("Media/Original")
        let possibleExts = ["jpg", "jpeg", "png", "heic", "mp4", "mov", "m4v"]
        var fileURL: URL?

        for ext in possibleExts {
            let legacy = originalDir.appendingPathComponent("media_\(mediaId.uuidString).\(ext)")
            let modern = originalDir.appendingPathComponent("\(mediaId.uuidString)_original.\(ext)")
            if FileManager.default.fileExists(atPath: legacy.path) { fileURL = legacy; break }
            if FileManager.default.fileExists(atPath: modern.path) { fileURL = modern; break }
        }

        if let url = fileURL {
            fileName = url.lastPathComponent
            mimeType = mimeTypeForExtension(url.pathExtension.lowercased())

            if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) {
                if let size = attributes[.size] as? Int64 { fileSize = size }
                if let ctime = attributes[.creationDate] as? Date { createdAt = ctime }
            }
        }

        return MediaExportMetadata(
            id: mediaId.uuidString,
            noteId: noteId.uuidString,
            fileName: fileName,
            mimeType: mimeType,
            fileSize: fileSize,
            createdAt: createdAt,
            type: nil,
            width: nil,
            height: nil,
            duration: nil,
            thumbnailFileName: nil,
            optimizedFileName: nil
        )
    }

    private func mimeTypeForExtension(_ ext: String) -> String {
        switch ext {
        case "jpg", "jpeg": "image/jpeg"
        case "png": "image/png"
        case "heic": "image/heic"
        case "mp4": "video/mp4"
        case "mov": "video/quicktime"
        case "m4v": "video/x-m4v"
        default: "application/octet-stream"
        }
    }

}
