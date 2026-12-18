import TeumCore
import Foundation

public enum SchemaValidation {
    // MARK: - AudioRecording

    public static func audioRecording(_ recording: AudioRecording) -> ValidationResult<AudioRecording> {
        var errors: [String] = []

        var fileName = recording.fileName
        let sanitized = Validators.sanitizeFileName(fileName)
        if sanitized != fileName {
            errors.append("AudioRecording: sanitized fileName from '\(fileName)' to '\(sanitized)'")
            fileName = sanitized
        }

        var duration = recording.duration
        if !duration.isFinite || duration < 0 {
            errors.append("AudioRecording: invalid duration \(duration), defaulting to 0")
            duration = 0
        }

        var fileSize = recording.fileSize
        if fileSize < 0 {
            errors.append("AudioRecording: negative fileSize \(fileSize), defaulting to 0")
            fileSize = 0
        }

        // Pass-through other fields
        let fixed = AudioRecording(
            id: recording.id,
            noteId: recording.noteId,
            fileName: fileName,
            duration: duration,
            fileSize: fileSize,
            createdAt: recording.createdAt,
            transcription: recording.transcription,
            transcriptionLanguage: recording.transcriptionLanguage
        )

        return ValidationResult(value: fixed, errors: errors)
    }

    // MARK: - MediaAttachment

    // swiftlint:disable:next function_body_length
    public static func mediaAttachment(_ media: MediaAttachment) -> ValidationResult<MediaAttachment> {
        var errors: [String] = []

        var original = media.originalFileName
        let sanitizedOriginal = Validators.sanitizeFileName(original)
        if sanitizedOriginal != original {
            errors.append("MediaAttachment: sanitized originalFileName from '\(original)' to '\(sanitizedOriginal)'")
            original = sanitizedOriginal
        }

        var thumbnail = media.thumbnailFileName
        if let thumbnailName = thumbnail {
            let sanitizedThumbnail = Validators.sanitizeFileName(thumbnailName)
            if sanitizedThumbnail != thumbnailName {
                errors.append(
                    "MediaAttachment: sanitized thumbnailFileName from '\(thumbnailName)' to '\(sanitizedThumbnail)'"
                )
                thumbnail = sanitizedThumbnail
            }
        }

        var optimized = media.optimizedFileName
        if let optimizedName = optimized {
            let sanitizedOptimized = Validators.sanitizeFileName(optimizedName)
            if sanitizedOptimized != optimizedName {
                errors.append(
                    "MediaAttachment: sanitized optimizedFileName from '\(optimizedName)' to '\(sanitizedOptimized)'"
                )
                optimized = sanitizedOptimized
            }
        }

        var fileSize = media.fileSize
        if fileSize < 0 {
            errors.append("MediaAttachment: negative fileSize \(fileSize), defaulting to 0")
            fileSize = 0
        }

        var width = media.width
        if let widthValue = width, widthValue < 0 {
            errors.append("MediaAttachment: negative width \(widthValue), defaulting to nil")
            width = nil
        }

        var height = media.height
        if let heightValue = height, heightValue < 0 {
            errors.append("MediaAttachment: negative height \(heightValue), defaulting to nil")
            height = nil
        }

        var duration = media.duration
        if let durationValue = duration, !durationValue.isFinite || durationValue < 0 {
            errors.append("MediaAttachment: invalid duration \(String(describing: duration)), defaulting to nil")
            duration = nil
        }

        let fixed = MediaAttachment(
            id: media.id,
            noteId: media.noteId,
            type: media.type,
            originalFileName: original,
            thumbnailFileName: thumbnail,
            optimizedFileName: optimized,
            fileSize: fileSize,
            width: width,
            height: height,
            duration: duration,
            createdAt: media.createdAt,
            textOverlay: media.textOverlay,
            displayOrder: media.displayOrder,
            processingStatus: media.processingStatus
        )
        return ValidationResult(value: fixed, errors: errors)
    }
}

// MARK: - Enhanced Export Schemas

// These validate decoded EnhancedExportData without changing its structure,
// but will drop or sanitize invalid elements.

// MARK: - DayNote schema (Note metadata)

public enum NoteSchemas {
    public static func dayNote(_ note: DayNote) -> ValidationResult<DayNote> {
        var errors: [String] = []
        let text = note.text // charCount is derived from text by DayNote itself
        // Enforce uniqueness in UUID arrays, preserving first-seen order
        var audioIds = note.audioRecordingIds
        if let ids = audioIds {
            var seen = Set<UUID>()
            let unique = ids.filter { seen.insert($0).inserted }
            if unique.count != ids.count { errors.append("DayNote: removed duplicate audioRecordingIds") }
            audioIds = unique
        }
        var mediaIds = note.mediaAttachmentIds
        if let ids = mediaIds {
            var seen = Set<UUID>()
            let unique = ids.filter { seen.insert($0).inserted }
            if unique.count != ids.count { errors.append("DayNote: removed duplicate mediaAttachmentIds") }
            mediaIds = unique
        }
        let fixed = DayNote(
            id: note.id,
            date: note.date,
            text: text,
            audioRecordingIds: audioIds,
            transcriptionStatus: note.transcriptionStatus,
            mediaAttachmentIds: mediaIds,
            deletedAt: note.deletedAt
        )
        return ValidationResult(value: fixed, errors: errors)
    }
}
