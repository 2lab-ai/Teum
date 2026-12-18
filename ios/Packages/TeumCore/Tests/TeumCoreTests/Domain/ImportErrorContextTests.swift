@testable import TeumCore
import Foundation
import Testing

@Suite("Import Error Context Tests")
struct ImportErrorContextTests {
    // MARK: - ImportErrorContext Creation Tests

    @Test("ImportErrorContext basic creation")
    func importErrorContextCreation() {
        let context = ImportErrorContext(
            itemType: .note,
            itemIdentifier: "note-123",
            itemDescription: "Test note from 2025-01-01",
            failureReason: "Invalid date format",
            recoverable: true,
            suggestedAction: "Use ISO 8601 date format"
        )

        #expect(context.itemType == .note)
        #expect(context.itemIdentifier == "note-123")
        #expect(context.itemDescription == "Test note from 2025-01-01")
        #expect(context.failureReason == "Invalid date format")
        #expect(context.recoverable == true)
        #expect(context.suggestedAction == "Use ISO 8601 date format")
    }

    @Test("ImportErrorContext with minimal parameters")
    func importErrorContextMinimal() {
        let context = ImportErrorContext(
            itemType: .audioFile,
            itemIdentifier: "audio-001.m4a",
            itemDescription: nil,
            failureReason: "File not found"
        )

        #expect(context.itemType == .audioFile)
        #expect(context.itemIdentifier == "audio-001.m4a")
        #expect(context.itemDescription == nil)
        #expect(context.failureReason == "File not found")
        #expect(context.recoverable == false)
        #expect(context.suggestedAction == nil)
    }

    @Test("ImportErrorContext for different item types")
    func importErrorContextItemTypes() {
        let itemTypes: [ImportErrorContext.ImportItemType] = [
            .note, .audioFile, .mediaFile, .metadata,
            .zipArchive, .jsonData, .csvData, .markdownData,
        ]

        for itemType in itemTypes {
            let context = ImportErrorContext(
                itemType: itemType,
                itemIdentifier: "test-id",
                itemDescription: nil,
                failureReason: "Test failure"
            )
            #expect(context.itemType == itemType)
        }
    }

    // MARK: - ImportError with Context Tests

    @Test("ImportError with context - fileNotReadable")
    func importErrorFileNotReadableWithContext() {
        let context = ImportErrorContext(
            itemType: .zipArchive,
            itemIdentifier: "export.zip",
            itemDescription: "Main export archive",
            failureReason: "Permission denied",
            recoverable: true,
            suggestedAction: "Check file permissions"
        )

        let error = ImportError.fileNotReadable(context: context)

        #expect(error.errorDescription?.contains("Could not read") ?? false)
        #expect(error.errorDescription?.contains("zipArchive") ?? false)
        #expect(error.errorDescription?.contains("export.zip") ?? false)
        #expect(error.errorDescription?.contains("Permission denied") ?? false)
        #expect(error.recoverySuggestion == "Check file permissions")
        #expect(error.isRecoverable == true)
    }

    @Test("ImportError with context - validationFailed")
    func importErrorValidationFailedWithContext() {
        let validationErrors = [
            ValidationError.invalidDate(0, "2025-13-01"),
            ValidationError.emptyNoteText(1),
        ]

        let context = ImportErrorContext(
            itemType: .jsonData,
            itemIdentifier: "notes.json",
            itemDescription: "Exported notes data",
            failureReason: "Multiple validation errors",
            recoverable: false,
            suggestedAction: "Fix date formats and empty notes"
        )

        let error = ImportError.validationFailed(validationErrors, context: context)

        #expect(error.errorDescription?.contains("Validation failed") ?? false)
        #expect(error.errorDescription?.contains("jsonData") ?? false)
        #expect(error.errorDescription?.contains("notes.json") ?? false)
        #expect(error.errorDescription?.contains("2 errors") ?? false)
        #expect(error.recoverySuggestion == "Fix date formats and empty notes")
        #expect(error.isRecoverable == false)
    }

    @Test("ImportError with context - audioProcessingFailed")
    func importErrorAudioProcessingFailedWithContext() {
        let context = ImportErrorContext(
            itemType: .audioFile,
            itemIdentifier: "recording-001.m4a",
            itemDescription: "Voice recording from 2025-01-15",
            failureReason: "Unsupported codec",
            recoverable: false,
            suggestedAction: "Convert to AAC codec"
        )

        let error = ImportError.audioProcessingFailed(context: context)

        #expect(error.errorDescription?.contains("Audio processing failed") ?? false)
        #expect(error.errorDescription?.contains("recording-001.m4a") ?? false)
        #expect(error.errorDescription?.contains("Unsupported codec") ?? false)
        #expect(error.recoverySuggestion == "Convert to AAC codec")
        #expect(error.isRecoverable == false)
    }

    @Test("ImportError with context - metadataCorrupted")
    func importErrorMetadataCorruptedWithContext() {
        let context = ImportErrorContext(
            itemType: .metadata,
            itemIdentifier: "export-metadata",
            itemDescription: "Export metadata v1.2.0",
            failureReason: "Invalid JSON structure",
            recoverable: true,
            suggestedAction: "Re-export data from source"
        )

        let error = ImportError.metadataCorrupted(context: context)

        #expect(error.errorDescription?.contains("Metadata corrupted") ?? false)
        #expect(error.errorDescription?.contains("metadata") ?? false)
        #expect(error.errorDescription?.contains("export-metadata") ?? false)
        #expect(error.errorDescription?.contains("Invalid JSON structure") ?? false)
        #expect(error.recoverySuggestion == "Re-export data from source")
        #expect(error.isRecoverable == true)
    }

    // MARK: - Error Categorization Tests

    @Test("Error categorization by severity")
    func errorCategorizationBySeverity() {
        // Critical errors - should stop processing
        let criticalErrors: [ImportError] = [
            .databaseError(NSError(domain: "db", code: 1), context: nil),
            .fileSystemError("Disk full", context: nil),
            .insufficientStorage(context: ImportErrorContext(
                itemType: .zipArchive,
                itemIdentifier: "large.zip",
                itemDescription: nil,
                failureReason: "Not enough space"
            )),
        ]

        for error in criticalErrors {
            #expect(error.errorDescription != nil)
            // Critical errors typically not recoverable
            #expect(error.isRecoverable == false || error.recoverySuggestion != nil)
        }

        // Item-level errors - affect single items
        let itemErrors: [ImportError] = [
            .dateParsingFailed(context: ImportErrorContext(
                itemType: .note,
                itemIdentifier: "note-1",
                itemDescription: nil,
                failureReason: "Invalid date",
                recoverable: true
            )),
            .idGenerationFailed(context: ImportErrorContext(
                itemType: .note,
                itemIdentifier: "note-2",
                itemDescription: nil,
                failureReason: "UUID conflict",
                recoverable: true
            )),
        ]

        for error in itemErrors {
            #expect(error.isRecoverable == true)
            #expect(error.recoverySuggestion != nil)
        }
    }

    @Test("Error context preservation through operations")
    func errorContextPreservation() {
        let originalContext = ImportErrorContext(
            itemType: .note,
            itemIdentifier: "note-123",
            itemDescription: "Important note",
            failureReason: "Processing failed",
            recoverable: true,
            suggestedAction: "Retry import"
        )

        // Create error with context
        let error = ImportError.dateParsingFailed(context: originalContext)

        // Verify context is preserved in error
        #expect(error.errorDescription?.contains("note-123") ?? false)
        #expect(error.errorDescription?.contains("Processing failed") ?? false)
        #expect(error.recoverySuggestion == "Retry import")
        #expect(error.isRecoverable == true)

        // Test that context survives error propagation
        func processError(_ error: ImportError) -> String {
            error.errorDescription ?? "No description"
        }

        let description = processError(error)
        #expect(description.contains("note-123"))
    }

    // MARK: - Error Recovery Suggestion Tests

    @Test("Error recovery suggestions")
    func errorRecoverySuggestions() {
        struct TestCase {
            let error: ImportError
            let shouldHaveSuggestion: Bool
            let expectedKeywords: [String]
        }

        let testCases = [
            TestCase(
                error: .unsupportedFormat(context: ImportErrorContext(
                    itemType: .csvData,
                    itemIdentifier: "data.csv",
                    itemDescription: nil,
                    failureReason: "CSV not supported",
                    suggestedAction: "Use JSON format"
                )),
                shouldHaveSuggestion: true,
                expectedKeywords: ["JSON"]
            ),
            TestCase(
                error: .dateParsingFailed(context: ImportErrorContext(
                    itemType: .note,
                    itemIdentifier: "note-1",
                    itemDescription: nil,
                    failureReason: "Invalid date",
                    suggestedAction: "Use ISO 8601 format"
                )),
                shouldHaveSuggestion: true,
                expectedKeywords: ["ISO 8601"]
            ),
            TestCase(
                error: .audioProcessingFailed(context: ImportErrorContext(
                    itemType: .audioFile,
                    itemIdentifier: "audio.m4a",
                    itemDescription: nil,
                    failureReason: "Corrupted",
                    suggestedAction: "Check audio file integrity"
                )),
                shouldHaveSuggestion: true,
                expectedKeywords: ["Check", "audio"]
            ),
        ]

        for testCase in testCases {
            let suggestion = testCase.error.recoverySuggestion

            if testCase.shouldHaveSuggestion {
                #expect(suggestion != nil)
                for keyword in testCase.expectedKeywords {
                    #expect(suggestion?.contains(keyword) ?? false)
                }
            } else {
                #expect(suggestion == nil)
            }
        }
    }

    // MARK: - Complex Error Scenario Tests

    @Test("Error context for batch operations")
    func errorContextForBatchOperations() {
        // Test error context when processing multiple items
        let batchContext = ImportErrorContext(
            itemType: .jsonData,
            itemIdentifier: "batch-001",
            itemDescription: "Batch of 100 notes",
            failureReason: "5 notes failed validation",
            recoverable: true,
            suggestedAction: "Review failed notes and fix validation issues"
        )

        let batchError = ImportError.validationFailed(
            [
                ValidationError.invalidDate(10, "bad-date-1"),
                ValidationError.emptyNoteText(25),
                ValidationError.characterCountMismatch(30, expected: 100, actual: 50),
                ValidationError.invalidAudioReference(45, "missing-audio"),
                ValidationError.futureDateNotAllowed(60, "2030-01-01"),
            ],
            context: batchContext
        )

        #expect(batchError.errorDescription?.contains("5 errors") ?? false)
        #expect(batchError.errorDescription?.contains("batch-001") ?? false)
        #expect(batchError.isRecoverable == true)
        #expect(batchError.recoverySuggestion?.contains("Review failed notes") ?? false)
    }
}
