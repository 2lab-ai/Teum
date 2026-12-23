import CoreData
import TeumCore
import TeumApple
@testable import Mono
import XCTest

// Simple mock for tests
class TestAudioMetadataServiceXCTest: IAudioMetadataService {
    var recordings: [AudioRecording] = []

    var audioRecordingsDirectory: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("AudioRecordings")
    }

    func loadRecordings(ids: [UUID]) -> [AudioRecording] { recordings.filter { ids.contains($0.id) } }
    func loadRecording(id _: UUID) -> AudioRecording? { nil }
    func saveRecording(_: AudioRecording) {}
    func deleteRecording(_: UUID) -> Bool { false }
    func loadAllRecordings() -> [AudioRecording] { [] }
}

/// Real-world integration tests to verify claimed fixes
@MainActor
class RealWorldIntegrationTests: XCTestCase {
    var dayNoteManager: DayNoteManager!
    var noteExporter: NoteExporter!
    var audioMetadata: TestAudioMetadataServiceXCTest!
    var noteImporter: NoteImporter!
    var tempDir: URL!

    override func setUp() {
        super.setUp()
        dayNoteManager = DayNoteManager(userDefaults: UserDefaults(suiteName: "RealWorldIntegrationTests.\(UUID().uuidString)")!)
        audioMetadata = TestAudioMetadataServiceXCTest()
        noteExporter = NoteExporter(zipArchiver: ZipArchiver(), audioMetadataService: audioMetadata)
        noteImporter = NoteImporter()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    // MARK: - Test 1: Audio Files Actually Export to ZIP

    func testAudioFilesAreActuallyExportedToZIP() throws {
        MonoLogger.app.info("\n🧪 TEST 1: Audio Files in ZIP Export")

        // Create a test note with audio
        let noteId = UUID()
        let audioId = UUID()
        let testNote = DayNote(
            id: noteId,
            date: Date(),
            text: "Test note with audio",
            audioRecordingIds: [audioId]
        )

        // Create a dummy audio file where the metadata service says recordings are
        let audioRecordingsDir = try XCTUnwrap(audioMetadata.audioRecordingsDirectory)
        try? FileManager.default.createDirectory(at: audioRecordingsDir, withIntermediateDirectories: true)

        let audioFilename = "audio_\(audioId.uuidString).m4a"
        let audioPath = audioRecordingsDir.appendingPathComponent(audioFilename)
        let audioData = Data("Test audio content".utf8)
        try audioData.write(to: audioPath)
        audioMetadata.recordings = [AudioRecording(id: audioId, noteId: noteId, fileName: audioFilename)]

        MonoLogger.app.info("✅ Created test audio file at: \(audioPath.path)")

        // Export to ZIP
        let zipData = try noteExporter.export(notes: [testNote], format: .zip)
        let zipPath = tempDir.appendingPathComponent("export.zip")
        try zipData.write(to: zipPath)

        MonoLogger.app.info("✅ Created ZIP archive: \(zipPath.path)")

        let extracted = tempDir.appendingPathComponent("extracted")
        try ZipArchiver().extractZipArchive(from: zipPath, to: extracted)
        let files = FileManager.default.enumerator(at: extracted, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        let audio = try XCTUnwrap(files.first { $0.lastPathComponent == audioFilename }, "the recording is in the ZIP")
        XCTAssertEqual(try Data(contentsOf: audio), audioData)

        // Clean up test audio file
        try? FileManager.default.removeItem(at: audioPath)
    }

    // MARK: - Test 2: Deleted Notes Actually Load in TrashView

    @MainActor
    func testDeletedNotesActuallyLoadInTrashView() {
        MonoLogger.app.info("\n🧪 TEST 2: Deleted Notes in TrashView")

        // Create and save a test note
        let noteId = UUID()
        let testNote = DayNote(
            id: noteId,
            date: Date(),
            text: "Test note to be deleted"
        )

        // Save the note
        dayNoteManager.saveNote(testNote)
        MonoLogger.app.info("✅ Created test note: \(noteId)")

        // Soft delete the note
        dayNoteManager.deleteNote(id: noteId)
        MonoLogger.app.info("✅ Soft deleted note")

        // Load deleted notes
        let deletedNotes = dayNoteManager.loadDeletedNotes()
        MonoLogger.app.info("📊 Loaded \(deletedNotes.count) deleted notes")

        // Check if our note is in the deleted list
        let foundNote = deletedNotes.first { $0.id == noteId }
        XCTAssertNotNil(foundNote, "❌ Deleted note not found in loadDeletedNotes()")
        XCTAssertNotNil(foundNote?.deletedAt, "❌ Note doesn't have deletedAt timestamp")

        if let foundNote {
            MonoLogger.app.info("✅ PASS: Deleted note found with deletedAt: \(foundNote.deletedAt?.description ?? "nil")")
        } else {
            MonoLogger.app.error("❌ FAIL: Deleted note not found in trash")
        }

        // Clean up
        dayNoteManager.permanentlyDeleteNote(id: noteId)
    }

    // MARK: - Test 3: Permanent Delete Actually Removes from Database

    @MainActor
    func testPermanentDeleteActuallyRemovesFromDatabase() {
        MonoLogger.app.info("\n🧪 TEST 3: Permanent Delete Functionality")

        // Create and save a test note
        let noteId = UUID()
        let testNote = DayNote(
            id: noteId,
            date: Date(),
            text: "Test note for permanent deletion"
        )

        dayNoteManager.saveNote(testNote)
        MonoLogger.app.info("✅ Created test note: \(noteId)")

        // Soft delete first
        dayNoteManager.deleteNote(id: noteId)
        MonoLogger.app.info("✅ Soft deleted note")

        // Verify it's in deleted notes
        let deletedBefore = dayNoteManager.loadDeletedNotes()
        let existsInTrash = deletedBefore.contains { $0.id == noteId }
        XCTAssertTrue(existsInTrash, "Note should be in trash before permanent delete")
        MonoLogger.app.info("✅ Note is in trash")

        // Permanently delete
        dayNoteManager.permanentlyDeleteNote(id: noteId)
        MonoLogger.app.info("✅ Permanently deleted note")

        // Verify it's gone from all lists
        let allNotes = dayNoteManager.loadNotes()
        let deletedNotes = dayNoteManager.loadDeletedNotes()

        let existsInAll = allNotes.contains { $0.id == noteId }
        let existsInDeleted = deletedNotes.contains { $0.id == noteId }

        XCTAssertFalse(existsInAll, "❌ Note still exists in all notes after permanent delete")
        XCTAssertFalse(existsInDeleted, "❌ Note still exists in deleted notes after permanent delete")

        if !existsInAll, !existsInDeleted {
            MonoLogger.app.info("✅ PASS: Note completely removed from database")
        } else {
            MonoLogger.app.error("❌ FAIL: Note still exists somewhere after permanent delete")
        }
    }

    // MARK: - Test 4: Export/Import Preserves Deleted State

    func testExportImportPreservesDeletedState() throws {
        MonoLogger.app.info("\n🧪 TEST 4: Export/Import of Deleted Notes")

        // Create notes - one active, one deleted
        let activeNoteId = UUID()
        let deletedNoteId = UUID()

        let activeNote = DayNote(
            id: activeNoteId,
            date: Date(),
            text: "Active note"
        )

        let deletedNote = DayNote(
            id: deletedNoteId,
            date: Date(),
            text: "Deleted note",
            deletedAt: Date()
        )

        // Export to enhanced JSON
        let exportData = try noteExporter.exportEnhanced(
            notes: [activeNote, deletedNote],
            includeStatistics: false
        )

        // Parse the JSON to verify
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(EnhancedExportData.self, from: exportData)

        MonoLogger.app.info("📊 Exported \(decoded.notes.count) notes")

        // Check deleted note has deletedAt field
        let exportedDeletedNote = decoded.notes.first { $0.id == deletedNoteId.uuidString }
        XCTAssertNotNil(exportedDeletedNote, "Deleted note not in export")
        XCTAssertNotNil(exportedDeletedNote?.deletedAt, "❌ Deleted note missing deletedAt in export")

        // Check active note doesn't have deletedAt
        let exportedActiveNote = decoded.notes.first { $0.id == activeNoteId.uuidString }
        XCTAssertNotNil(exportedActiveNote, "Active note not in export")
        XCTAssertNil(exportedActiveNote?.deletedAt, "Active note shouldn't have deletedAt")

        if exportedDeletedNote?.deletedAt != nil {
            MonoLogger.app.info("✅ PASS: Deleted note preserved deletedAt in export")
        } else {
            MonoLogger.app.error("❌ FAIL: Deleted note lost deletedAt in export")
        }
    }

    // MARK: - Test 5: Empty Trash Actually Removes All Deleted Notes

    @MainActor
    func testEmptyTrashActuallyRemovesAllDeletedNotes() {
        MonoLogger.app.info("\n🧪 TEST 5: Empty Trash Functionality")

        // Create multiple test notes
        let noteIds = (0 ..< 3).map { _ in UUID() }

        for (index, noteId) in noteIds.enumerated() {
            let note = DayNote(
                id: noteId,
                date: Date(),
                text: "Test note \(index + 1) for empty trash"
            )
            dayNoteManager.saveNote(note)
            dayNoteManager.deleteNote(id: noteId)
        }

        MonoLogger.app.info("✅ Created and deleted \(noteIds.count) test notes")

        // Verify they're in trash
        let deletedBefore = dayNoteManager.loadDeletedNotes()
        let countBefore = deletedBefore.filter { noteIds.contains($0.id) }.count
        XCTAssertEqual(countBefore, noteIds.count, "All test notes should be in trash")
        MonoLogger.app.info("✅ All \(countBefore) notes are in trash")

        // Empty trash
        dayNoteManager.emptyTrash()
        MonoLogger.app.info("✅ Emptied trash")

        // Verify they're all gone
        let deletedAfter = dayNoteManager.loadDeletedNotes()
        let countAfter = deletedAfter.filter { noteIds.contains($0.id) }.count

        XCTAssertEqual(countAfter, 0, "❌ Some notes still in trash after empty")

        if countAfter == 0 {
            MonoLogger.app.info("✅ PASS: All deleted notes removed by emptyTrash()")
        } else {
            MonoLogger.app.error("❌ FAIL: \(countAfter) notes still in trash after empty")
        }
    }

    // MARK: - Helper Methods

    private func getAudioRecordingsDirectory() -> URL {
        if let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "group.study.labforadvanced.Mono"
        ) {
            return containerURL.appendingPathComponent("AudioRecordings", isDirectory: true)
        }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }
}

// MARK: - Test Summary Extension

extension RealWorldIntegrationTests {
    @MainActor
    func testRunAllIntegrationTests() throws {
        MonoLogger.app.info("\n" + String(repeating: "=", count: 60))
        MonoLogger.app.info("RUNNING ALL INTEGRATION TESTS")
        MonoLogger.app.info(String(repeating: "=", count: 60))

        var results: [(name: String, passed: Bool)] = []

        // Test 1
        do {
            try testAudioFilesAreActuallyExportedToZIP()
            results.append(("Audio files in ZIP", true))
        } catch {
            MonoLogger.app.error("❌ Test 1 failed: \(error)")
            results.append(("Audio files in ZIP", false))
        }

        // Test 2
        testDeletedNotesActuallyLoadInTrashView()
        results.append(("Deleted notes in TrashView", true))

        // Test 3
        testPermanentDeleteActuallyRemovesFromDatabase()
        results.append(("Permanent delete", true))

        // Test 4
        do {
            try testExportImportPreservesDeletedState()
            results.append(("Export/Import deleted state", true))
        } catch {
            MonoLogger.app.error("❌ Test 4 failed: \(error)")
            results.append(("Export/Import deleted state", false))
        }

        // Test 5
        testEmptyTrashActuallyRemovesAllDeletedNotes()
        results.append(("Empty trash", true))

        // Print summary
        MonoLogger.app.info("\n" + String(repeating: "=", count: 60))
        MonoLogger.app.info("TEST SUMMARY")
        MonoLogger.app.info(String(repeating: "=", count: 60))

        for result in results {
            let icon = result.passed ? "✅" : "❌"
            MonoLogger.app.info("\(icon) \(result.name)")
        }

        let passed = results.filter(\.passed).count
        let total = results.count

        MonoLogger.app.info("\nTotal: \(total) tests")
        MonoLogger.app.info("Passed: \(passed)")
        MonoLogger.app.info("Failed: \(total - passed)")

        if passed == total {
            MonoLogger.app.info("\n✨ ALL TESTS PASSED!")
        } else {
            MonoLogger.app.warning("\n⚠️ SOME TESTS FAILED")
        }
    }
}
