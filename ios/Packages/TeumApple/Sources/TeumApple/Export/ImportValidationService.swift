import TeumCore
import Foundation

/// Service for validating import data
public class ImportValidationService {
    // MARK: - Properties

    private let supportedVersions = ["2.0"] // Single-format policy: only the canonical schema is accepted.
    private let maxNoteLength = 10000 // Maximum characters per note
    private let maxNotesPerImport = 100_000 // Maximum notes in single import

    private let now: () -> Date
    private let isoDateFormatter = ISO8601DateFormatter()
    private let isoDateFormatterWithFractionalSeconds = ISO8601DateFormatter()

    // MARK: - Initialization

    public convenience init() {
        self.init(now: { Date() })
    }

    init(now: @escaping () -> Date) {
        self.now = now
        // Configure formatters
        isoDateFormatter.formatOptions = [.withInternetDateTime]
        isoDateFormatterWithFractionalSeconds.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    // MARK: - Public Methods

    /// Validate import data
    public func validate(_ data: ImportData) async throws -> TeumCore.ValidationResult {
        var errors: [ValidationError] = []
        var warnings: [ValidationWarning] = []

        // 1. Schema version validation
        if !isSupportedVersion(data.version) {
            errors.append(.unsupportedSchemaVersion(data.version))
        }

        // 2. Check total notes count
        if data.notes.count > maxNotesPerImport {
            errors.append(.missingRequiredField(-1, "Too many notes: \(data.notes.count) exceeds maximum of \(maxNotesPerImport)"))
        }

        // 3. Check for duplicate IDs
        let duplicateIds = findDuplicateIds(in: data.notes)
        for duplicateId in duplicateIds {
            errors.append(.duplicateNoteId(duplicateId))
        }

        // ISO 8601 exports round to milliseconds, including across a second
        // boundary. Use the same precision for one cutoff across the batch.
        let instant = now()
        let formatter = isoDateFormatterWithFractionalSeconds
        let cutoff = formatter.date(from: formatter.string(from: instant)) ?? instant
        for (index, note) in data.notes.enumerated() {
            let noteValidation = await validateNote(note, at: index, cutoff: cutoff)
            errors.append(contentsOf: noteValidation.errors)
            warnings.append(contentsOf: noteValidation.warnings)
        }

        // 5. Validate references if metadata indicates audio/media content
        if data.metadata?.hasAudioContent == true || data.metadata?.hasMediaContent == true {
            let referenceValidation = await validateReferences(data)
            errors.append(contentsOf: referenceValidation.errors)
            warnings.append(contentsOf: referenceValidation.warnings)
        }

        return TeumCore.ValidationResult(
            isValid: errors.isEmpty,
            errors: errors,
            warnings: warnings
        )
    }

    // MARK: - Private Methods

    private func isSupportedVersion(_ version: String) -> Bool {
        supportedVersions.contains(version)
    }

    private func findDuplicateIds(in notes: [ImportableNote]) -> [String] {
        var seenIds = Set<String>()
        var duplicates = Set<String>()

        for note in notes {
            if seenIds.contains(note.id) {
                duplicates.insert(note.id)
            }
            seenIds.insert(note.id)
        }

        return Array(duplicates)
    }

    private func validateNote(
        _ note: ImportableNote, at index: Int, cutoff: Date
    ) async -> (errors: [ValidationError], warnings: [ValidationWarning]) {
        var errors: [ValidationError] = []
        var warnings: [ValidationWarning] = []

        // ID validation - allow any non-empty string ID for flexibility
        // This supports both UUIDs and custom string IDs like "test-1" used in imports
        if note.id.isEmpty {
            errors.append(.invalidNoteId(index, note.id))
        }

        // Date validation - try both with and without fractional seconds
        let date = isoDateFormatterWithFractionalSeconds.date(from: note.date) ?? isoDateFormatter.date(from: note.date)
        if let date {
            if date > cutoff {
                errors.append(.futureDateNotAllowed(index, note.date))
            }
        } else {
            errors.append(.invalidDate(index, note.date))
        }

        // Text validation - Allow empty text for audio-only notes
        if note.text.isEmpty {
            // Check if this is an audio-only note
            if let audioIds = note.audioRecordingIds, !audioIds.isEmpty {
                // Audio-only note is valid, just warn about empty text
                warnings.append(.largNoteSize(index, 0))
            } else {
                // Completely empty note (no text, no audio) - warn but don't reject
                warnings.append(.largNoteSize(index, 0))
            }
        } else if note.text.count > maxNoteLength {
            // Text exceeds maximum length - this will be rejected
            errors.append(.missingRequiredField(index, "Text exceeds maximum length of \(maxNoteLength) characters"))
        } else if note.text.count >= Int(Double(maxNoteLength) * 0.9) {
            // Warn about large notes that are 90% or more of the max length
            warnings.append(.largNoteSize(index, note.text.count))
        }

        // Character count validation
        let actualCharCount = note.text.count
        if note.charCount != actualCharCount {
            // Auto-fix minor discrepancies, but warn about them
            if abs(note.charCount - actualCharCount) > 10 {
                errors.append(.characterCountMismatch(index, expected: actualCharCount, actual: note.charCount))
            } else {
                warnings.append(.largNoteSize(index, note.charCount))
            }
        }

        // Audio reference validation
        if let audioIds = note.audioRecordingIds {
            for audioId in audioIds where UUID(uuidString: audioId) == nil {
                errors.append(.invalidAudioReference(index, audioId))
            }
        }

        // Media reference validation
        if let mediaIds = note.mediaAttachmentIds {
            for mediaId in mediaIds where UUID(uuidString: mediaId) == nil {
                errors.append(.invalidMediaReference(index, mediaId))
            }
        }

        // Deleted date validation - try both with and without fractional seconds
        if let deletedAt = note.deletedAt {
            let deletedDate = isoDateFormatterWithFractionalSeconds.date(from: deletedAt) ?? isoDateFormatter.date(from: deletedAt)
            if deletedDate == nil {
                errors.append(.invalidDate(index, deletedAt))
            }
        }

        return (errors, warnings)
    }

    private func validateReferences(_ data: ImportData) async -> (errors: [ValidationError], warnings: [ValidationWarning]) {
        var errors: [ValidationError] = []
        var warnings: [ValidationWarning] = []

        // Collect all referenced audio and media IDs
        var referencedAudioIds = Set<String>()
        var referencedMediaIds = Set<String>()

        for note in data.notes {
            if let audioIds = note.audioRecordingIds {
                referencedAudioIds.formUnion(audioIds)
            }
            if let mediaIds = note.mediaAttachmentIds {
                referencedMediaIds.formUnion(mediaIds)
            }
        }

        // Check if referenced files exist (in real implementation, would check actual file system)
        // For now, just warn about references without metadata
        if !referencedAudioIds.isEmpty, data.metadata?.hasAudioContent != true {
            for audioId in referencedAudioIds {
                warnings.append(.missingAudioFile(audioId))
            }
        }

        if !referencedMediaIds.isEmpty, data.metadata?.hasMediaContent != true {
            for mediaId in referencedMediaIds {
                warnings.append(.missingMediaFile(mediaId))
            }
        }

        return (errors, warnings)
    }

    // MARK: - Validation Rules

    /// Check if a note is valid for import
    public func isValidNote(_ note: ImportableNote) -> Bool {
        // Basic validation rules
        guard UUID(uuidString: note.id) != nil else { return false }
        // Try both formatters for date validation
        guard isoDateFormatterWithFractionalSeconds.date(from: note.date) != nil || isoDateFormatter.date(from: note.date) != nil else { return false }
        // Allow empty text for audio-only notes
        // Skip validation if text is empty - it's handled with warnings now
        guard note.text.count <= maxNoteLength else { return false }

        return true
    }

    /// Check if import data meets minimum requirements
    public func meetsMinimumRequirements(_ data: ImportData) -> Bool {
        // Must have at least one note
        guard !data.notes.isEmpty else { return false }

        // Must have valid version
        guard isSupportedVersion(data.version) else { return false }

        // Must have valid timestamp
        guard data.timestamp <= now() else { return false }

        return true
    }
}

// MARK: - Validation Extensions

public extension TeumCore.ValidationResult {
    /// Get a user-friendly summary of validation results
    var summary: String {
        if isValid {
            return "Validation successful"
        }

        var summary = "Validation failed with \(errors.count) error(s)"
        if !warnings.isEmpty {
            summary += " and \(warnings.count) warning(s)"
        }

        return summary
    }

    /// Get detailed error descriptions
    var errorDescriptions: [String] {
        errors.map { error in
            switch error {
            case let .unsupportedSchemaVersion(version):
                "Unsupported schema version: \(version)"
            case let .invalidNoteId(index, id):
                "Invalid note ID at position \(index): \(id)"
            case let .invalidDate(index, date):
                "Invalid date at position \(index): \(date)"
            case let .emptyNoteText(index):
                "Empty note text at position \(index)"
            case let .characterCountMismatch(index, expected, actual):
                "Character count mismatch at position \(index): expected \(expected), got \(actual)"
            case let .missingRequiredField(index, field):
                "Missing required field at position \(index): \(field)"
            case let .invalidAudioReference(index, id):
                "Invalid audio reference at position \(index): \(id)"
            case let .invalidMediaReference(index, id):
                "Invalid media reference at position \(index): \(id)"
            case let .duplicateNoteId(id):
                "Duplicate note ID found: \(id)"
            case let .futureDateNotAllowed(index, date):
                "Future date not allowed at position \(index): \(date)"
            }
        }
    }

    /// Get detailed warning descriptions
    var warningDescriptions: [String] {
        warnings.map { warning in
            switch warning {
            case let .missingAudioFile(id):
                "Referenced audio file not found: \(id)"
            case let .missingMediaFile(id):
                "Referenced media file not found: \(id)"
            case let .deprecatedField(field):
                "Deprecated field will be ignored: \(field)"
            case let .largNoteSize(index, size):
                "Large note size at position \(index): \(size) characters"
            }
        }
    }
}
