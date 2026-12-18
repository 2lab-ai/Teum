import AVFoundation
import TeumCore
// swiftlint:disable file_length
import Foundation

/// Service for importing notes from various formats
public class NoteImporter {
    // MARK: - Helper Types

    private struct ImportApplyResult {
        let imported: Int
        let updated: Int
        let skipped: Int
        let failed: Int
        let errors: [TeumCore.ImportError]
        let notes: [DayNote]
    }

    // MARK: - Properties

    private let validationService: ImportValidationService
    let logger: ILogger
    let zipArchiver: IZipArchiver?
    let mediaManager: IMediaManager?
    let audioMetadataService: IAudioMetadataService?

    let isoDateFormatter = ISO8601DateFormatter()
    let isoDateFormatterWithFractionalSeconds = ISO8601DateFormatter()
    let decoder = JSONDecoder()

    // MARK: - Initialization

    public init(
        validationService: ImportValidationService? = nil,
        logger: ILogger? = nil,
        zipArchiver: IZipArchiver? = nil,
        mediaManager: IMediaManager? = nil,
        audioMetadataService: IAudioMetadataService? = nil
    ) {
        self.validationService = validationService ?? ImportValidationService()
        self.logger = logger ?? ConsoleLogger()
        self.zipArchiver = zipArchiver
        self.mediaManager = mediaManager
        self.audioMetadataService = audioMetadataService

        // Configure date formatters
        isoDateFormatter.formatOptions = [.withInternetDateTime]
        isoDateFormatterWithFractionalSeconds.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        decoder.dateDecodingStrategy = .iso8601
    }

    // MARK: - Public Methods

    /// Import notes from data and return imported DayNotes
    @MainActor
    // swiftlint:disable:next function_body_length
    public func importNotes(
        from data: Data,
        format: ImportFormat,
        options: ImportOptions = ImportOptions(),
        progressHandler: ((Double, String) async -> Void)? = nil
    ) async throws -> (result: TeumCore.ImportResult, notes: [DayNote]) {
        logger.info("NOTEIMPORTER.IMPORTNOTES STARTED: format=\(format.rawValue)")
        logger.info("Data size: \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))")
        let optionsStr = "preserveIds=\(options.preserveIds) importDeleted=\(options.importDeleted)"
        logger.info("Options \(optionsStr)")

        let startTime = Date()

        // 1. Parse import data based on format
        await progressHandler?(0.1, "Parsing \(format.rawValue) data...")
        logger.info("Step 1: Parsing import data...")
        let importData = try await parseImportData(data, format: format)
        logger.info("Parsed notes: \(importData.notes.count) from \(format.rawValue)")

        // 2. Validate data integrity (skip if validateReferences is false)
        await progressHandler?(0.3, "Validating \(importData.notes.count) notes...")
        logger.info("Step 2: Validating data integrity...")
        if options.validateReferences {
            let validationResult = try await validationService.validate(importData)
            guard validationResult.isValid else {
                logger.info("Validation failed: \(validationResult.errors)")
                let context = ImportErrorContext(
                    itemType: .jsonData,
                    itemIdentifier: "import_data_\(importData.timestamp)",
                    itemDescription: "Import data with \(importData.notes.count) notes",
                    failureReason: "\(validationResult.errors.count) validation errors found",
                    recoverable: true,
                    suggestedAction: "Review the validation errors and fix the import data"
                )
                throw TeumCore.ImportError.validationFailed(validationResult.errors, context: context)
            }
            logger.info("Validation passed")
        } else {
            logger.info("Skipping validation (validateReferences=false)")
        }

        // 3. One format only: an export of another version is rejected, never converted
        await progressHandler?(0.4, "Checking data compatibility...")
        let currentVersion = "2.0"
        guard importData.version == currentVersion else {
            throw TeumCore.ImportError.migrationFailed("Export format \(importData.version) is not supported; this version reads \(currentVersion)")
        }
        let migratedData = importData

        // 4. Convert to notes. Notes that already exist are decided once, by the duplicate
        //    strategy, when the caller saves them (`NoteBook.importNotes`).
        await progressHandler?(0.8, "Importing notes...")
        logger.info("Step 4: Converting notes...")
        let result = try await applyImport(migratedData, options: options)
        logger.info("Applied import: imported=\(result.imported) updated=\(result.updated) skipped=\(result.skipped)")

        let duration = Date().timeIntervalSince(startTime)

        let importResult = TeumCore.ImportResult(
            totalProcessed: migratedData.notes.count,
            imported: result.imported,
            updated: result.updated,
            skipped: result.skipped,
            failed: result.failed,
            errors: result.errors,
            duration: duration
        )

        let msg = "Import result: total=\(importResult.totalProcessed) imported=\(importResult.imported) "
            + "updated=\(importResult.updated) skipped=\(importResult.skipped) failed=\(importResult.failed) "
            + "duration=\(String(format: "%.2f", duration))s notesOut=\(result.notes.count)"
        logger.info(msg)

        return (result: importResult, notes: result.notes)
    }

    /// Import from GitHub backup with encryption
    public func importFromGitHubBackup(
        _ encryptedData: Data,
        seedPhrase: String
    ) async throws -> (result: TeumCore.ImportResult, notes: [DayNote]) {
        // Decrypt data using seed phrase
        let decryptedData = try decryptGitHubBackup(encryptedData, seedPhrase: seedPhrase)
        return try await importNotes(from: decryptedData, format: .githubBackup)
    }

    // MARK: - Private Methods

    private func parseImportData(_ data: Data, format: ImportFormat) async throws -> ImportData {
        switch format {
        case .json, .githubBackup: try await parseJSONImport(data)
        case .csv: try parseCSVImport(data)
        case .markdown: try parseMarkdownImport(data)
        case .zip: try await parseZipImport(data)
        }
    }

    // swiftlint:disable:next function_body_length
    func parseJSONImport(_ data: Data) async throws -> ImportData {
        // Decode the Teum export envelope first.
        do {
            // Move JSON decoding to background thread to avoid blocking main thread
            let enhancedRaw = try await Task.detached(priority: .userInitiated) { [decoder] in
                try decoder.decode(EnhancedExportData.self, from: data)
            }.value
            // Skip schema validation without EnhancedSchemas dependency
            // In production, this should be injected as a service
            let enhancedData = enhancedRaw
            return ImportData(
                version: enhancedData.schemaVersion,
                timestamp: enhancedData.exportDate,
                notes: enhancedData.notes.map { note in
                    ImportableNote(
                        id: note.id,
                        date: note.date,
                        text: note.text,
                        charCount: note.charCount,
                        // Prefer note-embedded IDs when metadata arrays are missing
                        audioRecordingIds: note.audioRecordingIds ??
                            enhancedData.audioMetadata?.filter { $0.noteId == note.id }.map(\.id),
                        transcriptionStatus: note.transcriptionStatus,
                        mediaAttachmentIds: note.mediaAttachmentIds ??
                            enhancedData.mediaMetadata?.filter { $0.noteId == note.id }.map(\.id),
                        deletedAt: note.deletedAt,
                        tags: nil,
                        links: nil
                    )
                },
                metadata: ImportMetadata(
                    exportSource: enhancedData.exportSource,
                    exportVersion: enhancedData.schemaVersion,
                    totalNotes: enhancedData.notes.count,
                    hasAudioContent: !(enhancedData.audioMetadata?.isEmpty ?? true),
                    hasMediaContent: !(enhancedData.mediaMetadata?.isEmpty ?? true)
                )
            )
        } catch {
            logger.info("Export envelope parsing failed: \(error.localizedDescription); trying direct ImportData")
        }

        // Try direct ImportData format (test/internal canonical model)
        if let importData = try? await Task.detached(priority: .userInitiated) { [decoder] in
            try? decoder.decode(ImportData.self, from: data)
        }.value {
            return importData
        }

        let dataSize = ByteCountFormatter.string(
            fromByteCount: Int64(data.count),
            countStyle: .file
        )
        let context = ImportErrorContext(
            itemType: .jsonData,
            itemIdentifier: "unknown_format",
            itemDescription: "Import data size: \(dataSize)",
            failureReason: "Could not parse data as JSON, CSV, or any supported format",
            recoverable: false,
            suggestedAction: "Ensure the file is in a supported format (JSON, CSV, Markdown, or ZIP)"
        )
        throw TeumCore.ImportError.unsupportedFormat(context: context)
    }

    // swiftlint:disable:next function_body_length
    private func applyImport(_ importData: ImportData, options: ImportOptions) async throws -> ImportApplyResult {
        logger.info("NoteImporter.applyImport - Starting to apply import")
        logger.info("Processing notes: \(importData.notes.count)")
        logger.info("Options: preserveIds=\(options.preserveIds) importDeleted=\(options.importDeleted)")

        var imported = 0
        var updated = 0
        var skipped = 0
        var failed = 0
        var errors: [TeumCore.ImportError] = []
        var notesToAdd: [DayNote] = []

        for (index, importNote) in importData.notes.enumerated() {
            logger.info("Processing note \(index + 1)/\(importData.notes.count): ID=\(importNote.id)")
            do {
                // Convert ImportableNote to DayNote
                let noteId = resolveNoteId(from: importNote.id, preserveIds: options.preserveIds)

                // Try parsing date with both formatters (with and without fractional seconds)
                let noteDate = isoDateFormatterWithFractionalSeconds.date(from: importNote.date) ??
                    isoDateFormatter.date(from: importNote.date)
                guard let noteDate else {
                    logger.error("Failed to parse date for note \(importNote.id): \(importNote.date)")
                    let context = ImportErrorContext(
                        itemType: .note,
                        itemIdentifier: importNote.id,
                        itemDescription: "Note with text: \(String(importNote.text.prefix(50)))...",
                        failureReason: "Invalid date format: '\(importNote.date)'",
                        recoverable: true,
                        suggestedAction: "Ensure date is in ISO 8601 format (YYYY-MM-DDTHH:MM:SS.sssZ)"
                    )
                    errors.append(TeumCore.ImportError.dateParsingFailed(context: context))
                    failed += 1
                    continue
                }

                // Skip deleted notes if option disabled
                if importNote.deletedAt != nil, !options.importDeleted {
                    logger.info("Skipping deleted note (importDeleted=false)")
                    skipped += 1
                    continue
                }

                logger.info("Note deletedAt=\(importNote.deletedAt ?? "nil") importDeleted=\(options.importDeleted)")

                // Create DayNote
                let deletedAtDate = resolveDeletedAt(
                    importNote: importNote,
                    importDeleted: options.importDeleted
                )

                // Handle empty text for audio-only notes
                let noteText = resolveNoteText(importNote)

                let dayNote = DayNote(
                    id: noteId,
                    date: noteDate,
                    text: noteText,
                    audioRecordingIds: importNote.audioRecordingIds?.compactMap { UUID(uuidString: $0) },
                    transcriptionStatus: importNote.transcriptionStatus.flatMap { TranscriptionStatus(rawValue: $0) },
                    mediaAttachmentIds: importNote.mediaAttachmentIds?.compactMap { UUID(uuidString: $0) },
                    // nil when importDeleted=true (restores deleted notes), or note was never deleted
                    deletedAt: deletedAtDate
                )

                let deletedDesc = deletedAtDate?.description ?? "nil"
                let transcriptionDesc = importNote.transcriptionStatus ?? "nil"
                logger.info("Created DayNote with deletedAt=\(deletedDesc), transcriptionStatus=\(transcriptionDesc)")

                notesToAdd.append(dayNote)
                imported += 1
            } catch {
                logger.error("Failed to process note \(importNote.id): \(error.localizedDescription)")
                let context = ImportErrorContext(
                    itemType: .note,
                    itemIdentifier: importNote.id,
                    itemDescription: "Note at index \(index + 1)/\(importData.notes.count)",
                    failureReason: error.localizedDescription,
                    recoverable: true,
                    suggestedAction: "Check database connection and storage availability"
                )
                failed += 1
                errors.append(TeumCore.ImportError.databaseError(error, context: context))
            }
        }

        let summary = "imported=\(imported) updated=\(updated) skipped=\(skipped) "
            + "failed=\(failed) toAdd=\(notesToAdd.count)"
        logger.info("applyImport completed: \(summary)")

        return ImportApplyResult(
            imported: imported,
            updated: updated,
            skipped: skipped,
            failed: failed,
            errors: errors,
            notes: notesToAdd
        )
    }

    private func decryptGitHubBackup(_ encryptedData: Data, seedPhrase _: String) throws -> Data {
        // This would use GitHubEncryptor from the existing code
        // For now, returning as-is for compilation
        encryptedData
    }

    // MARK: - Helper Methods for Reducing Complexity

    /// The file's id with "preserve IDs" (importing the same file again then finds the same
    /// notes), a new id without. An id that is not a UUID gets a new one.
    private func resolveNoteId(from importId: String, preserveIds: Bool) -> UUID {
        if preserveIds, let uuid = UUID(uuidString: importId) { return uuid }
        return UUID()
    }

    private func resolveNoteText(_ importNote: ImportableNote) -> String {
        if importNote.text.isEmpty {
            // Check if this is an audio-only note
            if let audioIds = importNote.audioRecordingIds, !audioIds.isEmpty {
                "(Audio recording)"
            } else {
                // Completely empty note - use minimal placeholder
                ""
            }
        } else {
            importNote.text
        }
    }

    private func resolveDeletedAt(importNote: ImportableNote, importDeleted: Bool) -> Date? {
        // When importDeleted=true, restore deleted notes (set deletedAt to nil)
        // When importDeleted=false, deleted notes are already skipped above
        if importDeleted, importNote.deletedAt != nil {
            // When importDeleted=true and note was deleted, restore it by setting deletedAt to nil
            nil
        } else if let deletedAtStr = importNote.deletedAt {
            // This case only happens when importDeleted=false, but shouldn't reach here
            // (deleted notes are skipped above). Keep for safety.
            isoDateFormatterWithFractionalSeconds.date(from: deletedAtStr) ??
                isoDateFormatter.date(from: deletedAtStr)
        } else {
            // Note was never deleted, keep as nil
            nil
        }
    }
}

// MARK: - Supporting Types

// Note: EnhancedExportData, AudioExportMetadata, and MediaExportMetadata are defined in NoteExporter.swift
