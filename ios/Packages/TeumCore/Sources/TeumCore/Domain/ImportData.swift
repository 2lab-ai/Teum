// swiftlint:disable file_length

import Foundation

// MARK: - Import Data Models

/// Main data structure for import operations
public struct ImportData: Codable {
    public let version: String
    public let timestamp: Date
    public let notes: [ImportableNote]
    public let metadata: ImportMetadata?

    public init(
        version: String,
        timestamp: Date,
        notes: [ImportableNote],
        metadata: ImportMetadata?
    ) {
        self.version = version
        self.timestamp = timestamp
        self.notes = notes
        self.metadata = metadata
    }
}

/// Represents a note that can be imported
public struct ImportableNote: Codable {
    public let id: String
    public let date: String
    public let text: String
    public let charCount: Int
    public let audioRecordingIds: [String]?
    public let transcriptionStatus: String?
    public let mediaAttachmentIds: [String]?
    public let deletedAt: String?
    public let tags: [String]?
    public let links: [String]?

    public init(
        id: String,
        date: String,
        text: String,
        charCount: Int,
        audioRecordingIds: [String]?,
        transcriptionStatus: String? = nil,
        mediaAttachmentIds: [String]? = nil,
        deletedAt: String? = nil,
        tags: [String]? = nil,
        links: [String]? = nil
    ) {
        self.id = id
        self.date = date
        self.text = text
        self.charCount = charCount
        self.audioRecordingIds = audioRecordingIds
        self.transcriptionStatus = transcriptionStatus
        self.mediaAttachmentIds = mediaAttachmentIds
        self.deletedAt = deletedAt
        self.tags = tags
        self.links = links
    }
}

/// Metadata about the imported data
public struct ImportMetadata: Codable {
    public let exportSource: String
    public let exportVersion: String
    public let totalNotes: Int
    public let hasAudioContent: Bool
    public let hasMediaContent: Bool
    public let hasLinks: Bool
    public let hasTags: Bool

    public init(
        exportSource: String,
        exportVersion: String,
        totalNotes: Int,
        hasAudioContent: Bool,
        hasMediaContent: Bool,
        hasLinks: Bool = false,
        hasTags: Bool = false
    ) {
        self.exportSource = exportSource
        self.exportVersion = exportVersion
        self.totalNotes = totalNotes
        self.hasAudioContent = hasAudioContent
        self.hasMediaContent = hasMediaContent
        self.hasLinks = hasLinks
        self.hasTags = hasTags
    }
}

// MARK: - Import Options

/// Options for controlling import behavior
public struct ImportOptions {
    public let duplicateStrategy: DuplicateStrategy
    public let preserveIds: Bool
    public let validateReferences: Bool
    public let importDeleted: Bool

    public init(
        duplicateStrategy: DuplicateStrategy = .skip,
        preserveIds: Bool = true,
        validateReferences: Bool = true,
        importDeleted: Bool = false
    ) {
        self.duplicateStrategy = duplicateStrategy
        self.preserveIds = preserveIds
        self.validateReferences = validateReferences
        self.importDeleted = importDeleted
    }

    public enum DuplicateStrategy {
        case skip
        case replace
        case createNew
        case merge
    }
}

// MARK: - Import Results

/// Result of an import operation
public struct ImportResult {
    public let totalProcessed: Int
    public let imported: Int
    public let updated: Int
    public let skipped: Int
    public let failed: Int
    public let errors: [ImportError]
    public let duration: TimeInterval

    public init(
        totalProcessed: Int,
        imported: Int,
        updated: Int,
        skipped: Int,
        failed: Int,
        errors: [ImportError],
        duration: TimeInterval
    ) {
        self.totalProcessed = totalProcessed
        self.imported = imported
        self.updated = updated
        self.skipped = skipped
        self.failed = failed
        self.errors = errors
        self.duration = duration
    }

    /// Share of notes handled without an error. A note skipped on purpose (already stored, or a
    /// trashed note not imported) counts as handled.
    public var successRate: Double {
        guard totalProcessed > 0 else { return 0 }
        return Double(totalProcessed - failed) / Double(totalProcessed)
    }
}

// MARK: - Import Error Context

/// Detailed error context for import failures
public struct ImportErrorContext {
    public let itemType: ImportItemType
    public let itemIdentifier: String
    public let itemDescription: String?
    public let failureReason: String
    public let recoverable: Bool
    public let suggestedAction: String?

    public init(
        itemType: ImportItemType,
        itemIdentifier: String,
        itemDescription: String?,
        failureReason: String,
        recoverable: Bool = false,
        suggestedAction: String? = nil
    ) {
        self.itemType = itemType
        self.itemIdentifier = itemIdentifier
        self.itemDescription = itemDescription
        self.failureReason = failureReason
        self.recoverable = recoverable
        self.suggestedAction = suggestedAction
    }

    public enum ImportItemType {
        case note
        case audioFile
        case mediaFile
        case metadata
        case zipArchive
        case jsonData
        case csvData
        case markdownData
    }
}

// MARK: - Import Errors

/// Errors that can occur during import
public enum ImportError: LocalizedError {
    case fileNotReadable(context: ImportErrorContext)
    case fileTooLarge(context: ImportErrorContext)
    case unsupportedFormat(context: ImportErrorContext)
    case validationFailed([ValidationError], context: ImportErrorContext? = nil)
    case migrationFailed(String, context: ImportErrorContext? = nil)
    case databaseError(Error, context: ImportErrorContext? = nil)
    case networkError(Error, context: ImportErrorContext? = nil)
    case insufficientStorage(context: ImportErrorContext)
    case cancelled(context: ImportErrorContext? = nil)
    case fileSystemError(String, context: ImportErrorContext? = nil)
    case audioProcessingFailed(context: ImportErrorContext)
    case metadataCorrupted(context: ImportErrorContext)
    case dateParsingFailed(context: ImportErrorContext)
    case idGenerationFailed(context: ImportErrorContext)


    public var errorDescription: String? {
        switch self {
        case let .fileNotReadable(context):
            return "Could not read \(context.itemType) '\(context.itemIdentifier)': \(context.failureReason)"
        case let .fileTooLarge(context):
            return "File '\(context.itemIdentifier)' is too large: \(context.failureReason)"
        case let .unsupportedFormat(context):
            return "Unsupported format for '\(context.itemIdentifier)': \(context.failureReason)"
        case let .validationFailed(errors, context):
            if let ctx = context {
                return "Validation failed for \(ctx.itemType) '\(ctx.itemIdentifier)': " +
                    "\(errors.count) errors - \(ctx.failureReason)"
            }
            return "Import validation failed: \(errors.count) errors found"
        case let .migrationFailed(details, context):
            if let ctx = context {
                return "Migration failed for \(ctx.itemType) '\(ctx.itemIdentifier)': \(details)"
            }
            return "Schema migration failed: \(details)"
        case let .databaseError(error, context):
            if let ctx = context {
                return "Database error for \(ctx.itemType) '\(ctx.itemIdentifier)': \(error.localizedDescription)"
            }
            return "Database error: \(error.localizedDescription)"
        case let .networkError(error, context):
            if let ctx = context {
                return "Network error for \(ctx.itemType) '\(ctx.itemIdentifier)': \(error.localizedDescription)"
            }
            return "Network error: \(error.localizedDescription)"
        case let .insufficientStorage(context):
            return "Insufficient storage for \(context.itemType) '\(context.itemIdentifier)': \(context.failureReason)"
        case let .cancelled(context):
            if let ctx = context {
                return "Import cancelled while processing \(ctx.itemType) '\(ctx.itemIdentifier)'"
            }
            return "Import was cancelled by user"
        case let .fileSystemError(details, context):
            if let ctx = context {
                return "File system error for \(ctx.itemType) '\(ctx.itemIdentifier)': \(details)"
            }
            return "File system error: \(details)"
        case let .audioProcessingFailed(context):
            return "Audio processing failed for '\(context.itemIdentifier)': \(context.failureReason)"
        case let .metadataCorrupted(context):
            return "Metadata corrupted for \(context.itemType) '\(context.itemIdentifier)': \(context.failureReason)"
        case let .dateParsingFailed(context):
            return "Date parsing failed for note '\(context.itemIdentifier)': \(context.failureReason)"
        case let .idGenerationFailed(context):
            return "ID generation failed for note '\(context.itemIdentifier)': \(context.failureReason)"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case let .unsupportedFormat(context):
            context.suggestedAction ?? "Try exporting from Teum in JSON format for best compatibility"
        case let .validationFailed(_, context):
            context?.suggestedAction ?? "Check the import file for corrupted or missing data"
        case let .insufficientStorage(context):
            context.suggestedAction ?? "Free up some storage space and try again"
        case let .networkError(_, context):
            context?.suggestedAction ?? "Check your internet connection and try again"
        case let .fileSystemError(_, context):
            context?.suggestedAction ?? "Check file permissions and available disk space"
        case let .audioProcessingFailed(context):
            context.suggestedAction ?? "Check that the audio file is not corrupted and is in a supported format"
        case let .metadataCorrupted(context):
            context.suggestedAction ?? "Try re-exporting the data or contact support"
        case let .dateParsingFailed(context):
            context.suggestedAction ?? "Ensure dates are in ISO 8601 format"
        case let .idGenerationFailed(context):
            context.suggestedAction ?? "Try importing with 'preserveIds' option disabled"
        case let .fileNotReadable(context):
            context.suggestedAction
        case let .fileTooLarge(context):
            context.suggestedAction ?? "Try splitting the import into smaller chunks"
        case let .cancelled(context):
            context?.suggestedAction
        case let .databaseError(_, context):
            context?.suggestedAction
        case let .migrationFailed(_, context):
            context?.suggestedAction
        default: nil
        }
    }

    /// Whether this error is potentially recoverable
    public var isRecoverable: Bool {
        switch self {
        case let .fileNotReadable(context),
             let .fileTooLarge(context),
             let .unsupportedFormat(context),
             let .insufficientStorage(context),
             let .audioProcessingFailed(context),
             let .metadataCorrupted(context),
             let .dateParsingFailed(context),
             let .idGenerationFailed(context):
            context.recoverable
        case let .validationFailed(_, context),
             let .migrationFailed(_, context),
             let .databaseError(_, context),
             let .networkError(_, context),
             let .fileSystemError(_, context),
             let .cancelled(context):
            context?.recoverable ?? false
        default: false
        }
    }
}

/// Validation errors for import data
public enum ValidationError: Equatable {
    case unsupportedSchemaVersion(String)
    case invalidNoteId(Int, String)
    case invalidDate(Int, String)
    case emptyNoteText(Int)
    case characterCountMismatch(Int, expected: Int, actual: Int)
    case missingRequiredField(Int, String)
    case invalidAudioReference(Int, String)
    case invalidMediaReference(Int, String)
    case duplicateNoteId(String)
    case futureDateNotAllowed(Int, String)
}

/// Validation warnings (non-fatal issues)
public enum ValidationWarning: Equatable {
    case missingAudioFile(String)
    case missingMediaFile(String)
    case deprecatedField(String)
    case largNoteSize(Int, Int)
}

/// Result of validation
public struct ValidationResult {
    public let isValid: Bool
    public let errors: [ValidationError]
    public let warnings: [ValidationWarning]

    public init(
        isValid: Bool,
        errors: [ValidationError],
        warnings: [ValidationWarning]
    ) {
        self.isValid = isValid
        self.errors = errors
        self.warnings = warnings
    }
}

// MARK: - Import Formats

/// Supported import formats
public enum ImportFormat: String, CaseIterable {
    case json = "JSON"
    case csv = "CSV"
    case markdown = "Markdown"
    case githubBackup = "GitHub Backup"
    case zip = "ZIP Archive"

    public var fileExtension: String {
        switch self {
        case .json: "json"
        case .csv: "csv"
        case .markdown: "md"
        case .githubBackup: "json"
        case .zip: "zip"
        }
    }

    public var mimeType: String {
        switch self {
        case .json, .githubBackup: "application/json"
        case .csv: "text/csv"
        case .markdown: "text/markdown"
        case .zip: "application/zip"
        }
    }
}
