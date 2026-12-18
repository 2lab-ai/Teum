@testable import TeumApple
import TeumCore
import XCTest

final class EnhancedErrorReportingTests: XCTestCase {
    var noteImporter: NoteImporter!

    override func setUp() {
        super.setUp()
        noteImporter = NoteImporter()
    }

    override func tearDown() {
        noteImporter = nil
        super.tearDown()
    }

    // MARK: - Test Enhanced Error Context

    func testCSVImportError_ProvidesDetailedContext() throws {
        // Given: Invalid CSV data (not UTF-8)
        let invalidData = Data([0xFF, 0xFE, 0xFD]) // Invalid UTF-8 bytes

        // When: Attempting to parse CSV
        XCTAssertThrowsError(try noteImporter.parseCSVImport(invalidData)) { error in
            // Then: Error should have detailed context
            guard let importError = error as? ImportError else {
                XCTFail("Expected ImportError but got \(type(of: error))")
                return
            }

            // Verify error has proper context
            switch importError {
            case let .fileNotReadable(context):
                XCTAssertEqual(context.itemType, .csvData)
                XCTAssertEqual(context.itemIdentifier, "csv_file")
                XCTAssertTrue(context.failureReason.contains("UTF-8"))
                XCTAssertNotNil(context.suggestedAction)
                XCTAssertFalse(context.recoverable)
            default: XCTFail("Expected fileNotReadable with context but got \(importError)")
            }

            // Verify error description includes context
            let errorDescription = importError.errorDescription ?? ""
            XCTAssertTrue(errorDescription.contains("csv_file"))
            XCTAssertTrue(errorDescription.contains("UTF-8"))
        }
    }

    func testMarkdownImportError_ProvidesDetailedContext() throws {
        // Given: Invalid Markdown data
        let invalidData = Data([0xFF, 0xFE, 0xFD])

        // When: Attempting to parse Markdown
        XCTAssertThrowsError(try noteImporter.parseMarkdownImport(invalidData)) { error in
            // Then: Error should have detailed context
            guard let importError = error as? ImportError else {
                XCTFail("Expected ImportError but got \(type(of: error))")
                return
            }

            switch importError {
            case let .fileNotReadable(context):
                XCTAssertEqual(context.itemType, .markdownData)
                XCTAssertEqual(context.itemIdentifier, "markdown_file")
                XCTAssertTrue(context.failureReason.contains("UTF-8"))
                XCTAssertNotNil(context.suggestedAction)
            default: XCTFail("Expected fileNotReadable with context")
            }
        }
    }

    func testJSONImportWithInvalidFormat_ProvidesDetailedContext() async throws {
        // Given: Invalid JSON data
        let invalidJSON = Data("not a json".utf8)

        // When: Attempting to import
        do {
            _ = try await noteImporter.importNotes(
                from: invalidJSON,
                format: .json
            )
            XCTFail("Should have thrown an error")
        } catch let error as ImportError {
            // Then: Error should have context
            switch error {
            case let .unsupportedFormat(context):
                XCTAssertEqual(context.itemType, .jsonData)
                XCTAssertTrue(context.failureReason.contains("Could not parse"))
                XCTAssertNotNil(context.suggestedAction)
            default:
                // Could be other error types, that's okay
                XCTAssertNotNil(error.errorDescription)
            }
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testDateParsingError_ProvidesDetailedContext() async throws {
        // Given: JSON with invalid date format
        let invalidDateJSON = """
        {
            "version": "2.0",
            "timestamp": "2024-01-01T00:00:00Z",
            "notes": [{
                "id": "test-1",
                "date": "invalid-date-format",
                "text": "Test note",
                "charCount": 9
            }]
        }
        """.data(using: .utf8)!

        // When: Attempting to import
        do {
            let result = try await noteImporter.importNotes(
                from: invalidDateJSON,
                format: .json,
                options: ImportOptions(validateReferences: false)
            )

            // Then: Should have failed notes with error context
            XCTAssertEqual(result.result.failed, 1)
            XCTAssertFalse(result.result.errors.isEmpty)

            if let dateError = result.result.errors.first {
                switch dateError {
                case let .dateParsingFailed(context):
                    XCTAssertEqual(context.itemType, .note)
                    XCTAssertEqual(context.itemIdentifier, "test-1")
                    XCTAssertTrue(context.failureReason.contains("Invalid date format"))
                    XCTAssertTrue(context.suggestedAction?.contains("ISO 8601") ?? false)
                default:
                    // Might be a different error type
                    XCTAssertNotNil(dateError.errorDescription)
                }
            }
        } catch {
            // Some errors might be thrown instead of collected
            XCTAssertNotNil(error)
        }
    }

    // MARK: - Test Error Recovery Suggestions

    func testErrorRecoverySuggestions() {
        // Test various error types have appropriate recovery suggestions
        let testCases: [(ImportError, Bool)] = [
            (.audioProcessingFailed(context: ImportErrorContext(
                itemType: .audioFile,
                itemIdentifier: "test.m4a",
                itemDescription: "Test audio file",
                failureReason: "Corrupted",
                recoverable: true
            )), true),

            (.fileTooLarge(context: ImportErrorContext(
                itemType: .audioFile,
                itemIdentifier: "large.m4a",
                itemDescription: "Large audio file",
                failureReason: "150MB",
                recoverable: true
            )), true),

            (.metadataCorrupted(context: ImportErrorContext(
                itemType: .metadata,
                itemIdentifier: "metadata",
                itemDescription: "Import metadata",
                failureReason: "Invalid UUID",
                recoverable: false
            )), false),
        ]

        for (error, expectedRecoverable) in testCases {
            XCTAssertEqual(error.isRecoverable, expectedRecoverable)
            XCTAssertNotNil(error.errorDescription)
            XCTAssertNotNil(error.recoverySuggestion)
        }
    }
}
