@testable import TeumCore
@testable import TeumApple
import Testing
import XCTest

/// Tests to verify that deleted notes are properly restored when importing with importDeleted=true
@MainActor
final class DeletedNoteImportTests: XCTestCase {
    var noteImporter: NoteImporter!

    override func setUp() {
        super.setUp()
        noteImporter = MainActor.assumeIsolated {
            NoteImporter()
        }
    }

    override func tearDown() {
        noteImporter = nil
        super.tearDown()
    }

    /// Test that deleted notes are SKIPPED when importDeleted is false
    func testImportDeletedNotes_WithImportDeletedFalse_ShouldSkip() async throws {
        // Given: Export data with a deleted note
        let exportData = """
        {
            "schemaVersion": "2.0",
            "exportDate": "2025-01-30T12:00:00Z",
            "exportSource": "Teum",
            "notes": [
                {
                    "id": "test-deleted-1",
                    "date": "2025-01-29T10:00:00Z",
                    "text": "This is a deleted note",
                    "charCount": 22,
                    "deletedAt": "2025-01-29T15:00:00Z"
                }
            ]
        }
        """.data(using: .utf8)!

        // When: Import with importDeleted = false
        let options = ImportOptions(
            duplicateStrategy: .createNew,
            preserveIds: true,
            validateReferences: false,
            importDeleted: false // Should skip deleted notes
        )

        let (result, notes) = try await noteImporter.importNotes(
            from: exportData,
            format: .json,
            options: options
        )

        // Then: No notes should be imported
        XCTAssertEqual(result.imported, 0, "Should not import deleted notes when importDeleted=false")
        XCTAssertEqual(result.skipped, 1, "Should skip 1 deleted note")
        XCTAssertEqual(notes.count, 0, "Should return empty notes array")
    }

    /// Test that deleted notes are RESTORED (made active) when importDeleted is true
    func testImportDeletedNotes_WithImportDeletedTrue_ShouldRestore() async throws {
        // Given: Export data with a deleted note with voice recording
        let exportData = """
        {
            "schemaVersion": "2.0",
            "exportDate": "2025-01-30T12:00:00Z",
            "exportSource": "Teum",
            "notes": [
                {
                    "id": "test-deleted-2",
                    "date": "2025-01-29T10:00:00Z",
                    "text": "This is a deleted note with voice",
                    "charCount": 34,
                    "deletedAt": "2025-01-29T15:00:00Z"
                }
            ],
            "audioMetadata": [
                {
                    "id": "550e8400-e29b-41d4-a716-446655440001",
                    "noteId": "test-deleted-2",
                    "fileName": "audio_550e8400-e29b-41d4-a716-446655440001.m4a",
                    "duration": 5.5,
                    "fileSize": 12345,
                    "createdAt": "2025-01-29T10:00:00Z"
                }
            ]
        }
        """.data(using: .utf8)!

        // When: Import with importDeleted = true
        let options = ImportOptions(
            duplicateStrategy: .createNew,
            preserveIds: true,
            validateReferences: false,
            importDeleted: true // Should import AND restore deleted notes
        )

        let (result, notes) = try await noteImporter.importNotes(
            from: exportData,
            format: .json,
            options: options
        )

        // Then: Note should be imported and RESTORED (deletedAt = nil)
        XCTAssertEqual(result.imported, 1, "Should import 1 note")
        XCTAssertEqual(result.skipped, 0, "Should not skip any notes")
        XCTAssertEqual(notes.count, 1, "Should return 1 note")

        if let importedNote = notes.first {
            XCTAssertNil(importedNote.deletedAt, "Imported note should be RESTORED (deletedAt should be nil)")
            XCTAssertEqual(importedNote.text, "This is a deleted note with voice")
            XCTAssertEqual(importedNote.audioRecordingIds?.count, 1, "Should preserve audio recording reference")
        }
    }

    /// Test importing mix of active and deleted notes
    func testImportMixedNotes_WithImportDeletedTrue() async throws {
        // Given: Export data with both active and deleted notes
        let exportData = """
        {
            "schemaVersion": "2.0",
            "exportDate": "2025-01-30T12:00:00Z",
            "exportSource": "Teum",
            "notes": [
                {
                    "id": "active-note-1",
                    "date": "2025-01-29T09:00:00Z",
                    "text": "This is an active note",
                    "charCount": 22
                },
                {
                    "id": "deleted-note-1",
                    "date": "2025-01-29T10:00:00Z",
                    "text": "This is a deleted note",
                    "charCount": 22,
                    "deletedAt": "2025-01-29T15:00:00Z"
                },
                {
                    "id": "active-note-2",
                    "date": "2025-01-29T11:00:00Z",
                    "text": "Another active note",
                    "charCount": 19
                }
            ]
        }
        """.data(using: .utf8)!

        // When: Import with importDeleted = true
        let options = ImportOptions(
            duplicateStrategy: .createNew,
            preserveIds: true,
            validateReferences: false,
            importDeleted: true
        )

        let (result, notes) = try await noteImporter.importNotes(
            from: exportData,
            format: .json,
            options: options
        )

        // Then: All notes should be imported and all should be active
        XCTAssertEqual(result.imported, 3, "Should import all 3 notes")
        XCTAssertEqual(result.skipped, 0, "Should not skip any notes")
        XCTAssertEqual(notes.count, 3, "Should return 3 notes")

        // Verify all notes are active (deletedAt = nil)
        for note in notes {
            XCTAssertNil(note.deletedAt, "All imported notes should be active (deletedAt = nil)")
        }

        // Verify specific notes
        if let deletedNote = notes.first(where: { $0.text == "This is a deleted note" }) {
            XCTAssertNil(deletedNote.deletedAt, "Previously deleted note should be restored")
        }
    }
}

// MARK: - Swift Testing Framework Tests

@Suite("Deleted Note Import Tests")
struct DeletedNoteImportSwiftTests {
    @Test("Deleted notes are skipped when importDeleted is false")
    func skipDeletedNotesWhenFlagIsFalse() async throws {
        let noteImporter = await NoteImporter()

        let exportData = """
        {
            "schemaVersion": "2.0",
            "exportDate": "2025-01-30T12:00:00Z",
            "exportSource": "Teum",
            "notes": [
                {
                    "id": "test-1",
                    "date": "2025-01-29T10:00:00Z",
                    "text": "Deleted note",
                    "charCount": 12,
                    "deletedAt": "2025-01-29T15:00:00Z"
                }
            ]
        }
        """.data(using: .utf8)!

        let options = ImportOptions(importDeleted: false)
        let (result, notes) = try await noteImporter.importNotes(
            from: exportData,
            format: .json,
            options: options
        )

        #expect(result.skipped == 1)
        #expect(notes.isEmpty)
    }

    @Test("Deleted notes are restored when importDeleted is true")
    func restoreDeletedNotesWhenFlagIsTrue() async throws {
        let noteImporter = await NoteImporter()

        let exportData = """
        {
            "schemaVersion": "2.0",
            "exportDate": "2025-01-30T12:00:00Z",
            "exportSource": "Teum",
            "notes": [
                {
                    "id": "test-2",
                    "date": "2025-01-29T10:00:00Z",
                    "text": "Deleted note to restore",
                    "charCount": 24,
                    "deletedAt": "2025-01-29T15:00:00Z"
                }
            ]
        }
        """.data(using: .utf8)!

        let options = ImportOptions(importDeleted: true)
        let (result, notes) = try await noteImporter.importNotes(
            from: exportData,
            format: .json,
            options: options
        )

        #expect(result.imported == 1)
        #expect(notes.count == 1)
        #expect(notes.first?.deletedAt == nil)
        #expect(notes.first?.text == "Deleted note to restore")
    }
}
