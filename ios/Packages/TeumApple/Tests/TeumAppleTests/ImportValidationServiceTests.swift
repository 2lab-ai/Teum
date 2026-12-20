@testable import TeumCore
@testable import TeumApple
import XCTest

final class ImportValidationServiceTests: XCTestCase {
    func testValidate_withUnsupportedVersion_fails() async throws {
        let svc = ImportValidationService()
        let data = ImportData(
            version: "0.5",
            timestamp: Date(),
            notes: [],
            metadata: nil
        )
        let result = try await svc.validate(data)
        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.errorDescriptions.contains(where: { $0.contains("Unsupported schema version") }))
    }

    func testValidate_withFutureDate_fails() async throws {
        let svc = ImportValidationService()
        let future = ISO8601DateFormatter().string(from: Date().addingTimeInterval(24 * 60 * 60))
        let note = ImportableNote(
            id: UUID().uuidString,
            date: future,
            text: "hello",
            charCount: 5,
            audioRecordingIds: nil,
            mediaAttachmentIds: nil,
            deletedAt: nil
        )
        let data = ImportData(version: "2.0", timestamp: Date(), notes: [note], metadata: nil)
        let result = try await svc.validate(data)
        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.errorDescriptions.contains(where: { $0.contains("Future date not allowed") }))
    }

    func testValidate_withDuplicateIds_reportsError() async throws {
        let svc = ImportValidationService()
        let id = UUID().uuidString
        let now = ISO8601DateFormatter().string(from: Date())
        let note1 = ImportableNote(id: id, date: now, text: "a", charCount: 1, audioRecordingIds: nil, mediaAttachmentIds: nil, deletedAt: nil)
        let note2 = ImportableNote(id: id, date: now, text: "b", charCount: 1, audioRecordingIds: nil, mediaAttachmentIds: nil, deletedAt: nil)
        let data = ImportData(version: "2.0", timestamp: Date(), notes: [note1, note2], metadata: nil)
        let result = try await svc.validate(data)
        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.errorDescriptions.contains(where: { $0.contains("Duplicate note ID") }))
    }

    func testIsValidNote_variants() {
        let svc = ImportValidationService()
        let fmt = ISO8601DateFormatter()
        let valid = ImportableNote(id: UUID().uuidString, date: fmt.string(from: Date()), text: "ok", charCount: 2, audioRecordingIds: nil, mediaAttachmentIds: nil, deletedAt: nil)
        XCTAssertTrue(svc.isValidNote(valid))

        let invalidId = ImportableNote(id: "not-a-uuid", date: fmt.string(from: Date()), text: "ok", charCount: 2, audioRecordingIds: nil, mediaAttachmentIds: nil, deletedAt: nil)
        XCTAssertFalse(svc.isValidNote(invalidId))

        let invalidDate = ImportableNote(id: UUID().uuidString, date: "bad-date", text: "ok", charCount: 2, audioRecordingIds: nil, mediaAttachmentIds: nil, deletedAt: nil)
        XCTAssertFalse(svc.isValidNote(invalidDate))

        // Empty text is now allowed for audio-only notes
        let emptyText = ImportableNote(id: UUID().uuidString, date: fmt.string(from: Date()), text: "", charCount: 0, audioRecordingIds: nil, mediaAttachmentIds: nil, deletedAt: nil)
        XCTAssertTrue(svc.isValidNote(emptyText))

        // Test that text exceeding max length is invalid
        let tooLongText = String(repeating: "a", count: 10001)
        let longText = ImportableNote(id: UUID().uuidString, date: fmt.string(from: Date()), text: tooLongText, charCount: tooLongText.count, audioRecordingIds: nil, mediaAttachmentIds: nil, deletedAt: nil)
        XCTAssertFalse(svc.isValidNote(longText))
    }

    // MARK: - Empty Text Note Tests

    func testValidate_withEmptyTextAndAudio_allowsAudioOnlyNote() async throws {
        let svc = ImportValidationService()
        let audioId = UUID().uuidString
        let note = ImportableNote(
            id: UUID().uuidString,
            date: ISO8601DateFormatter().string(from: Date()),
            text: "",
            charCount: 0,
            audioRecordingIds: [audioId],
            mediaAttachmentIds: nil,
            deletedAt: nil
        )
        let data = ImportData(version: "2.0", timestamp: Date(), notes: [note], metadata: ImportMetadata(exportSource: "test", exportVersion: "2.0", totalNotes: 1, hasAudioContent: true, hasMediaContent: false))
        let result = try await svc.validate(data)

        // Should be valid - audio-only notes are allowed
        XCTAssertTrue(result.isValid, "Audio-only notes with empty text should be valid")
        // Should have warning about empty text but not error
        XCTAssertTrue(result.warnings.contains { warning in
            if case let .largNoteSize(_, size) = warning, size == 0 {
                return true
            }
            return false
        }, "Should warn about empty text")
    }

    func testValidate_withEmptyTextNoAudio_generatesWarningNotError() async throws {
        let svc = ImportValidationService()
        let note = ImportableNote(
            id: UUID().uuidString,
            date: ISO8601DateFormatter().string(from: Date()),
            text: "",
            charCount: 0,
            audioRecordingIds: nil,
            mediaAttachmentIds: nil,
            deletedAt: nil
        )
        let data = ImportData(version: "2.0", timestamp: Date(), notes: [note], metadata: nil)
        let result = try await svc.validate(data)

        // Should be valid - empty notes generate warnings, not errors
        XCTAssertTrue(result.isValid, "Empty notes should be valid with warning")
        XCTAssertTrue(result.warnings.contains { warning in
            if case let .largNoteSize(_, size) = warning, size == 0 {
                return true
            }
            return false
        }, "Should warn about empty note")
    }

    func testValidate_withMultipleAudioIds_validatesCorrectly() async throws {
        let svc = ImportValidationService()
        let audioIds = [UUID().uuidString, UUID().uuidString, UUID().uuidString]
        let note = ImportableNote(
            id: UUID().uuidString,
            date: ISO8601DateFormatter().string(from: Date()),
            text: "",
            charCount: 0,
            audioRecordingIds: audioIds,
            mediaAttachmentIds: nil,
            deletedAt: nil
        )
        let data = ImportData(version: "2.0", timestamp: Date(), notes: [note], metadata: ImportMetadata(exportSource: "test", exportVersion: "2.0", totalNotes: 1, hasAudioContent: true, hasMediaContent: false))
        let result = try await svc.validate(data)

        XCTAssertTrue(result.isValid, "Note with multiple audio recordings should be valid")
    }

    func testValidate_withInvalidAudioId_generatesError() async throws {
        let svc = ImportValidationService()
        let note = ImportableNote(
            id: UUID().uuidString,
            date: ISO8601DateFormatter().string(from: Date()),
            text: "",
            charCount: 0,
            audioRecordingIds: ["not-a-uuid"],
            mediaAttachmentIds: nil,
            deletedAt: nil
        )
        let data = ImportData(version: "2.0", timestamp: Date(), notes: [note], metadata: ImportMetadata(exportSource: "test", exportVersion: "2.0", totalNotes: 1, hasAudioContent: true, hasMediaContent: false))
        let result = try await svc.validate(data)

        XCTAssertFalse(result.isValid, "Note with invalid audio ID should be invalid")
        XCTAssertTrue(result.errorDescriptions.contains { $0.contains("Invalid audio reference") })
    }

    // MARK: - Character Count Tests

    func testValidate_withMinorCharCountMismatch_generatesWarning() async throws {
        let svc = ImportValidationService()
        let note = ImportableNote(
            id: UUID().uuidString,
            date: ISO8601DateFormatter().string(from: Date()),
            text: "Hello",
            charCount: 7, // Minor mismatch (actual is 5)
            audioRecordingIds: nil,
            mediaAttachmentIds: nil,
            deletedAt: nil
        )
        let data = ImportData(version: "2.0", timestamp: Date(), notes: [note], metadata: nil)
        let result = try await svc.validate(data)

        // Should be valid with warning for minor mismatch
        XCTAssertTrue(result.isValid, "Minor character count mismatch should be valid")
        XCTAssertFalse(result.warnings.isEmpty, "Should have warning for mismatch")
    }

    func testValidate_withMajorCharCountMismatch_generatesError() async throws {
        let svc = ImportValidationService()
        let note = ImportableNote(
            id: UUID().uuidString,
            date: ISO8601DateFormatter().string(from: Date()),
            text: "Hello",
            charCount: 50, // Major mismatch (actual is 5)
            audioRecordingIds: nil,
            mediaAttachmentIds: nil,
            deletedAt: nil
        )
        let data = ImportData(version: "2.0", timestamp: Date(), notes: [note], metadata: nil)
        let result = try await svc.validate(data)

        XCTAssertFalse(result.isValid, "Major character count mismatch should be invalid")
        XCTAssertTrue(result.errorDescriptions.contains { $0.contains("Character count mismatch") })
    }

    // MARK: - Date Format Tests with Fractional Seconds

    func testValidate_usesExportPrecisionButRejectsNextMillisecond() async throws {
        let second = Date(timeIntervalSince1970: 1_700_000_000)
        let notes = ["2023-11-14T22:13:20.617Z", "2023-11-14T22:13:20.618Z", "2023-11-14T22:13:20.619Z"]
            .map { ImportableNote(id: UUID().uuidString, date: $0, text: "note", charCount: 4, audioRecordingIds: nil) }
        let data = ImportData(version: "2.0", timestamp: second, notes: notes, metadata: nil)
        let roundedUp = ImportValidationService(now: { second.addingTimeInterval(0.6176) })
        let result = try await roundedUp.validate(data)
        XCTAssertEqual(result.errors, [.futureDateNotAllowed(2, notes[2].date)])

        // A flat one-millisecond tolerance would incorrectly accept .618 here.
        let roundedDown = ImportValidationService(now: { second.addingTimeInterval(0.6172) })
        let earlier = try await roundedDown.validate(data)
        XCTAssertEqual(earlier.errors, [.futureDateNotAllowed(1, notes[1].date), .futureDateNotAllowed(2, notes[2].date)])
    }

    @MainActor
    func testImmediateMarkdownRoundTrip_whenMillisecondsRollIntoNextSecond() async throws {
        let instant = Date(timeIntervalSince1970: 1_700_000_000.9999)
        let note = DayNote(date: instant, text: "밀리초 경계")
        let exporter = NoteExporter(audioMetadataService: MockAudioMetadataService())
        let bytes = try exporter.export(notes: [note], format: .markdown, includeStatistics: false)
        let importer = NoteImporter(validationService: ImportValidationService(now: { instant }))
        let restored = try await importer.importNotes(from: bytes, format: .markdown)
        XCTAssertEqual(restored.result.imported, 1)
        XCTAssertEqual(restored.notes.first?.text, note.text)
        XCTAssertEqual(restored.notes.first?.date, Date(timeIntervalSince1970: 1_700_000_001))
    }

    func testValidate_withFractionalSeconds_acceptsBothFormats() async throws {
        let svc = ImportValidationService()
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let pastDate = Date(timeIntervalSince1970: 1_700_000_000.125)
        let note = ImportableNote(
            id: UUID().uuidString,
            date: formatter.string(from: pastDate),
            text: "Test",
            charCount: 4,
            audioRecordingIds: nil,
            mediaAttachmentIds: nil,
            deletedAt: formatter.string(from: pastDate)
        )
        let data = ImportData(version: "2.0", timestamp: Date(), notes: [note], metadata: nil)
        let result = try await svc.validate(data)

        XCTAssertTrue(result.isValid, "Should accept dates with fractional seconds")
    }

    func testValidate_withoutFractionalSeconds_acceptsStandardFormat() async throws {
        let svc = ImportValidationService()
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]

        let note = ImportableNote(
            id: UUID().uuidString,
            date: formatter.string(from: Date()),
            text: "Test",
            charCount: 4,
            audioRecordingIds: nil,
            mediaAttachmentIds: nil,
            deletedAt: formatter.string(from: Date())
        )
        let data = ImportData(version: "2.0", timestamp: Date(), notes: [note], metadata: nil)
        let result = try await svc.validate(data)

        XCTAssertTrue(result.isValid, "Should accept standard ISO8601 dates")
    }

    func testMeetsMinimumRequirements() {
        let svc = ImportValidationService()
        let fmt = ISO8601DateFormatter()
        let note = ImportableNote(id: UUID().uuidString, date: fmt.string(from: Date()), text: "ok", charCount: 2, audioRecordingIds: nil, mediaAttachmentIds: nil, deletedAt: nil)
        let valid = ImportData(version: "2.0", timestamp: Date(), notes: [note], metadata: nil)
        XCTAssertTrue(svc.meetsMinimumRequirements(valid))

        let invalidVersion = ImportData(version: "0.1", timestamp: Date(), notes: [note], metadata: nil)
        XCTAssertFalse(svc.meetsMinimumRequirements(invalidVersion))

        let empty = ImportData(version: "2.0", timestamp: Date(), notes: [], metadata: nil)
        XCTAssertFalse(svc.meetsMinimumRequirements(empty))

        let futureTs = ImportData(version: "2.0", timestamp: Date().addingTimeInterval(3600), notes: [note], metadata: nil)
        XCTAssertFalse(svc.meetsMinimumRequirements(futureTs))
    }

    // MARK: - Media Reference Validation Tests

    func testValidate_withMediaReferences_validatesCorrectly() async throws {
        let svc = ImportValidationService()
        let mediaIds = [UUID().uuidString, UUID().uuidString]
        let note = ImportableNote(
            id: UUID().uuidString,
            date: ISO8601DateFormatter().string(from: Date()),
            text: "Note with media",
            charCount: 15,
            audioRecordingIds: nil,
            mediaAttachmentIds: mediaIds,
            deletedAt: nil
        )
        let data = ImportData(version: "2.0", timestamp: Date(), notes: [note], metadata: ImportMetadata(exportSource: "test", exportVersion: "2.0", totalNotes: 1, hasAudioContent: false, hasMediaContent: true))
        let result = try await svc.validate(data)

        XCTAssertTrue(result.isValid, "Note with valid media references should be valid")
    }

    func testValidate_withInvalidMediaId_generatesError() async throws {
        let svc = ImportValidationService()
        let note = ImportableNote(
            id: UUID().uuidString,
            date: ISO8601DateFormatter().string(from: Date()),
            text: "Note with invalid media",
            charCount: 23,
            audioRecordingIds: nil,
            mediaAttachmentIds: ["invalid-media-id"],
            deletedAt: nil
        )
        let data = ImportData(version: "2.0", timestamp: Date(), notes: [note], metadata: ImportMetadata(exportSource: "test", exportVersion: "2.0", totalNotes: 1, hasAudioContent: false, hasMediaContent: true))
        let result = try await svc.validate(data)

        XCTAssertFalse(result.isValid, "Note with invalid media ID should be invalid")
        XCTAssertTrue(result.errorDescriptions.contains { $0.contains("Invalid media reference") })
    }

    func testValidate_withMixedAudioAndMedia_validatesAllReferences() async throws {
        let svc = ImportValidationService()
        let audioIds = [UUID().uuidString, UUID().uuidString]
        let mediaIds = [UUID().uuidString]
        let note = ImportableNote(
            id: UUID().uuidString,
            date: ISO8601DateFormatter().string(from: Date()),
            text: "Mixed content note",
            charCount: 18,
            audioRecordingIds: audioIds,
            mediaAttachmentIds: mediaIds,
            deletedAt: nil
        )
        let data = ImportData(
            version: "2.0",
            timestamp: Date(),
            notes: [note],
            metadata: ImportMetadata(exportSource: "test", exportVersion: "2.0", totalNotes: 1, hasAudioContent: true, hasMediaContent: true)
        )
        let result = try await svc.validate(data)

        XCTAssertTrue(result.isValid, "Note with both audio and media should be valid")
    }

    // MARK: - Edge Cases

    func testValidate_withMaxNotesLimit_generatesError() async throws {
        let svc = ImportValidationService()
        // Create array with too many notes (more than 100,000)
        var notes: [ImportableNote] = []
        for _ in 0 ..< 100_001 {
            notes.append(ImportableNote(
                id: UUID().uuidString,
                date: ISO8601DateFormatter().string(from: Date()),
                text: "Test",
                charCount: 4,
                audioRecordingIds: nil,
                mediaAttachmentIds: nil,
                deletedAt: nil
            ))
        }
        let data = ImportData(version: "2.0", timestamp: Date(), notes: notes, metadata: nil)
        let result = try await svc.validate(data)

        XCTAssertFalse(result.isValid, "Should reject import with too many notes")
        XCTAssertTrue(result.errorDescriptions.contains { $0.contains("Too many notes") })
    }

    func testValidate_withLargeNoteText_generatesWarning() async throws {
        let svc = ImportValidationService()
        let largeText = String(repeating: "a", count: 9999) // Just under limit
        let note = ImportableNote(
            id: UUID().uuidString,
            date: ISO8601DateFormatter().string(from: Date()),
            text: largeText,
            charCount: largeText.count,
            audioRecordingIds: nil,
            mediaAttachmentIds: nil,
            deletedAt: nil
        )
        let data = ImportData(version: "2.0", timestamp: Date(), notes: [note], metadata: nil)
        let result = try await svc.validate(data)

        XCTAssertTrue(result.isValid, "Large note under limit should be valid")
        XCTAssertTrue(result.warnings.contains { warning in
            if case let .largNoteSize(_, size) = warning, size == 9999 {
                return true
            }
            return false
        }, "Should warn about large note size")
    }
}
