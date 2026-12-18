@testable import TeumCore
import Foundation
import Testing

@Suite("Import Validation and Error Tests")
struct ImportValidationTests {
    @Test("ImportResult success rate calculation")
    func importResultSuccessRate() {
        // Test 100% success rate
        let result1 = ImportResult(
            totalProcessed: 10,
            imported: 10,
            updated: 0,
            skipped: 0,
            failed: 0,
            errors: [],
            duration: 1.0
        )
        #expect(result1.successRate == 1.0)

        // Test 50% success rate
        let result2 = ImportResult(
            totalProcessed: 10,
            imported: 5,
            updated: 0,
            skipped: 0,
            failed: 5,
            errors: [],
            duration: 1.0
        )
        #expect(result2.successRate == 0.5)

        // Test 0% success rate
        let result3 = ImportResult(
            totalProcessed: 10,
            imported: 0,
            updated: 0,
            skipped: 0,
            failed: 10,
            errors: [],
            duration: 1.0
        )
        #expect(result3.successRate == 0.0)

        // Test with updated items (imported + updated / total)
        let result4 = ImportResult(
            totalProcessed: 10,
            imported: 3,
            updated: 3,
            skipped: 0,
            failed: 4,
            errors: [],
            duration: 1.0
        )
        #expect(result4.successRate == 0.6) // (10 - 4 failed) / 10

        // Re-importing notes that are all stored already: skipped, not failed
        let reimport = ImportResult(
            totalProcessed: 10,
            imported: 0,
            updated: 0,
            skipped: 10,
            failed: 0,
            errors: [],
            duration: 1.0
        )
        #expect(reimport.successRate == 1.0)

        // Test empty result
        let result5 = ImportResult(
            totalProcessed: 0,
            imported: 0,
            updated: 0,
            skipped: 0,
            failed: 0,
            errors: [],
            duration: 0.0
        )
        #expect(result5.successRate == 0.0)
    }

    @Test("ValidationError variations")
    func validationErrorVariations() {
        let errors: [ValidationError] = [
            .unsupportedSchemaVersion("0.9"),
            .invalidNoteId(1, "invalid-id"),
            .invalidDate(2, "not-a-date"),
            .emptyNoteText(3),
            .characterCountMismatch(4, expected: 10, actual: 15),
            .missingRequiredField(5, "text"),
            .invalidAudioReference(6, "audio-999"),
            .invalidMediaReference(7, "media-999"),
            .duplicateNoteId("note-1"),
            .futureDateNotAllowed(8, "2030-01-01"),
        ]

        for error in errors {
            // Test that each error case can be created
            switch error {
            case let .unsupportedSchemaVersion(version):
                #expect(!version.isEmpty)
            case let .invalidNoteId(index, id):
                #expect(index >= 0)
                #expect(!id.isEmpty)
            case let .invalidDate(index, date):
                #expect(index >= 0)
                #expect(!date.isEmpty)
            case let .emptyNoteText(index):
                #expect(index >= 0)
            case let .characterCountMismatch(index, expected, actual):
                #expect(index >= 0)
                #expect(expected != actual)
            case let .missingRequiredField(index, field):
                #expect(index >= 0)
                #expect(!field.isEmpty)
            case let .invalidAudioReference(index, ref):
                #expect(index >= 0)
                #expect(!ref.isEmpty)
            case let .invalidMediaReference(index, ref):
                #expect(index >= 0)
                #expect(!ref.isEmpty)
            case let .duplicateNoteId(id):
                #expect(!id.isEmpty)
            case let .futureDateNotAllowed(index, date):
                #expect(index >= 0)
                #expect(!date.isEmpty)
            }
        }
    }

    @Test("ValidationWarning variations")
    func validationWarningVariations() {
        let warnings: [ValidationWarning] = [
            .missingAudioFile("audio-1.m4a"),
            .missingMediaFile("image-1.jpg"),
            .deprecatedField("oldField"),
            .largNoteSize(0, 100_000),
        ]

        for warning in warnings {
            switch warning {
            case let .missingAudioFile(file):
                #expect(!file.isEmpty)
            case let .missingMediaFile(file):
                #expect(!file.isEmpty)
            case let .deprecatedField(field):
                #expect(!field.isEmpty)
            case let .largNoteSize(index, size):
                #expect(index >= 0)
                #expect(size > 0)
            }
        }
    }

    @Test("ValidationResult")
    func validationResult() {
        let errors = [
            ValidationError.emptyNoteText(0),
            ValidationError.invalidDate(1, "bad-date"),
        ]

        let warnings = [
            ValidationWarning.missingAudioFile("audio.m4a"),
            ValidationWarning.largNoteSize(2, 50000),
        ]

        let result = ValidationResult(
            isValid: false,
            errors: errors,
            warnings: warnings
        )

        #expect(result.isValid == false)
        #expect(result.errors.count == 2)
        #expect(result.warnings.count == 2)

        let validResult = ValidationResult(
            isValid: true,
            errors: [],
            warnings: warnings
        )

        #expect(validResult.isValid == true)
        #expect(validResult.errors.isEmpty)
        #expect(validResult.warnings.count == 2)
    }

    @Test("Cyclomatic Complexity - ValidationError Processing")
    func validationErrorProcessingRefactored() {
        // Split complex validation into smaller functions
        let errors: [ValidationError] = createTestValidationErrors()

        for error in errors {
            validateError(error)
        }
    }

    // MARK: - Context-aware Import Error Tests

    @Test("ImportError with validation context")
    func importErrorWithValidationContext() {
        let validationErrors = [
            ValidationError.invalidDate(0, "2025-13-45"),
            ValidationError.emptyNoteText(1),
            ValidationError.characterCountMismatch(2, expected: 100, actual: 95),
        ]

        // Test with context
        let context = ImportErrorContext(
            itemType: .jsonData,
            itemIdentifier: "notes-export.json",
            itemDescription: "Export from 2025-01-30",
            failureReason: "3 validation errors found",
            recoverable: true,
            suggestedAction: "Fix validation errors and retry"
        )

        let errorWithContext = ImportError.validationFailed(validationErrors, context: context)

        #expect(errorWithContext.errorDescription?.contains("notes-export.json") ?? false)
        #expect(errorWithContext.errorDescription?.contains("3 errors") ?? false)
        #expect(errorWithContext.isRecoverable == true)
        #expect(errorWithContext.recoverySuggestion == "Fix validation errors and retry")

        // Test without context (legacy)
        let errorWithoutContext = ImportError.validationFailed(validationErrors, context: nil)

        #expect(errorWithoutContext.errorDescription?.contains("3 errors") ?? false)
        #expect(errorWithoutContext.isRecoverable == false)
        #expect(errorWithoutContext.recoverySuggestion != nil)
    }

    @Test("ImportError context for different file types")
    func importErrorContextForFileTypes() {
        let fileTypeTests = [
            (ImportErrorContext.ImportItemType.zipArchive, "backup.zip", "Archive extraction failed"),
            (ImportErrorContext.ImportItemType.csvData, "notes.csv", "CSV parsing error"),
            (ImportErrorContext.ImportItemType.markdownData, "notes.md", "Markdown format invalid"),
            (ImportErrorContext.ImportItemType.jsonData, "export.json", "JSON malformed"),
        ]

        for (itemType, filename, reason) in fileTypeTests {
            let context = ImportErrorContext(
                itemType: itemType,
                itemIdentifier: filename,
                itemDescription: nil,
                failureReason: reason,
                recoverable: true
            )

            let error = ImportError.unsupportedFormat(context: context)

            #expect(error.errorDescription?.contains(filename) ?? false)
            #expect(error.errorDescription?.contains(reason) ?? false)
            #expect(error.isRecoverable == true)
        }
    }

    private func createTestValidationErrors() -> [ValidationError] {
        [
            .unsupportedSchemaVersion("0.9"),
            .invalidNoteId(1, "invalid-id"),
            .invalidDate(2, "not-a-date"),
            .emptyNoteText(3),
            .characterCountMismatch(4, expected: 10, actual: 15),
        ]
    }

    private func validateError(_ error: ValidationError) {
        switch error {
        case let .unsupportedSchemaVersion(version):
            #expect(!version.isEmpty)
        case let .invalidNoteId(index, id):
            #expect(index >= 0)
            #expect(!id.isEmpty)
        case let .invalidDate(index, date):
            #expect(index >= 0)
            #expect(!date.isEmpty)
        case let .emptyNoteText(index):
            #expect(index >= 0)
        case let .characterCountMismatch(index, expected, actual):
            #expect(index >= 0)
            #expect(expected != actual)
        default: break
        }
    }

    // MARK: - Helper Methods for Context Testing

    private func createContextForError(
        itemType: ImportErrorContext.ImportItemType,
        recoverable: Bool = false
    ) -> ImportErrorContext {
        ImportErrorContext(
            itemType: itemType,
            itemIdentifier: "test-\(itemType)",
            itemDescription: "Test \(itemType) item",
            failureReason: "Test failure for \(itemType)",
            recoverable: recoverable,
            suggestedAction: recoverable ? "Retry the operation" : nil
        )
    }

    private func assertErrorHasContext(_ error: ImportError, expectedIdentifier: String) {
        guard let description = error.errorDescription else {
            Issue.record("Error should have description")
            return
        }
        #expect(description.contains(expectedIdentifier))
    }
}
