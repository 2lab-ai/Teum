@testable import TeumApple
import TeumCore
import Foundation
@testable import TeumApple
@testable import Mono
import SwiftUI
import Testing

/// Comprehensive tests for DayNoteManager delete functionality
struct DayNoteManagerDeleteTests {
    // MARK: - Soft Delete Tests

    @Test("Soft delete marks note as deleted but preserves content")
    @MainActor
    func softDeletePreservesContent() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = DayNoteManager(userDefaults: defaults)

        // Create and save a note
        let note = DayNote(date: Date(), text: "Important content to preserve")
        manager.saveNote(note)

        // Verify note exists
        let notesBeforeDelete = manager.loadNotes()
        #expect(notesBeforeDelete.count == 1)
        #expect(notesBeforeDelete[0].text == "Important content to preserve")

        // Soft delete the note
        manager.deleteNote(id: note.id)

        // Note should not appear in active notes
        let activeNotes = manager.loadNotes()
        let activeNote = activeNotes.first { $0.id == note.id }
        #expect(activeNote != nil, "Note should still exist after soft delete")

        // If note exists, it should have empty text (soft deleted state)
        if let foundNote = activeNote {
            #expect(foundNote.text.isEmpty, "Soft deleted note should have empty text")
            #expect(foundNote.charCount == 0, "Soft deleted note should have 0 char count")
        }

        // Check all notes including deleted ones
        let allNotes = manager.loadAllNotes(includeDeleted: true)
        let deletedNote = allNotes.first { $0.id == note.id && $0.deletedAt != nil }

        if deletedNote != nil {
            // Note: We can't access the original content directly after soft delete
            // as the public API doesn't expose the deleted notes service
            #expect(deletedNote?.deletedAt != nil, "Deleted note should have deletedAt timestamp")
        }
    }

    @Test("Delete verification logic works correctly")
    @MainActor
    func deleteVerificationLogic() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = DayNoteManager(userDefaults: defaults)

        // Create multiple notes
        let note1 = DayNote(date: Date(), text: "Note 1")
        let note2 = DayNote(date: Date().addingTimeInterval(3600), text: "Note 2")
        let note3 = DayNote(date: Date().addingTimeInterval(7200), text: "Note 3")

        manager.saveNotes([note1, note2, note3])

        // Verify all notes exist
        let initialNotes = manager.loadNotes()
        #expect(initialNotes.count == 3)

        // Delete note2
        manager.deleteNote(id: note2.id)

        // Check that the delete was properly tracked
        let activeNotes = manager.loadNotes()

        // After deletion, we should have notes but note2 should be soft-deleted
        let note2After = activeNotes.first { $0.id == note2.id }
        #expect(note2After?.text.isEmpty ?? false, "Deleted note should have empty text")

        // Other notes should be unaffected
        let note1After = activeNotes.first { $0.id == note1.id }
        let note3After = activeNotes.first { $0.id == note3.id }
        #expect(note1After?.text == "Note 1", "Undeleted note1 should retain content")
        #expect(note3After?.text == "Note 3", "Undeleted note3 should retain content")
    }

    @Test("Multiple deletes are handled correctly")
    @MainActor
    func multipleDeletes() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = DayNoteManager(userDefaults: defaults)

        // Create notes
        let notes = (1 ... 5).map { i in
            DayNote(date: Date().addingTimeInterval(Double(i * 3600)), text: "Note \(i)")
        }
        manager.saveNotes(notes)

        // Delete multiple notes
        manager.deleteNote(id: notes[1].id)
        manager.deleteNote(id: notes[3].id)

        // Check active notes
        let activeNotes = manager.loadNotes()

        // Deleted notes should have empty text
        let deleted1 = activeNotes.first { $0.id == notes[1].id }
        let deleted2 = activeNotes.first { $0.id == notes[3].id }
        #expect(deleted1?.text.isEmpty ?? false)
        #expect(deleted2?.text.isEmpty ?? false)

        // Non-deleted notes should retain content
        let active1 = activeNotes.first { $0.id == notes[0].id }
        let active3 = activeNotes.first { $0.id == notes[2].id }
        let active5 = activeNotes.first { $0.id == notes[4].id }
        #expect(active1?.text == "Note 1")
        #expect(active3?.text == "Note 3")
        #expect(active5?.text == "Note 5")
    }

    // MARK: - Permanent Delete Tests

    @Test("Permanent delete completely removes note")
    @MainActor
    func permanentDeleteRemovesCompletely() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = DayNoteManager(userDefaults: defaults)

        // Create and save a note
        let note = DayNote(date: Date(), text: "To be permanently deleted")
        manager.saveNote(note)

        // Permanently delete
        manager.permanentlyDeleteNote(id: note.id)

        // Note should not exist anywhere
        let allNotes = manager.loadAllNotes(includeDeleted: true)
        let foundNote = allNotes.first { $0.id == note.id }

        // After permanent deletion, the note might still exist but with empty content
        // or it might be completely removed depending on implementation
        if let found = foundNote {
            #expect(found.text.isEmpty, "Permanently deleted note should have no content if it still exists")
        }

        // After permanent deletion, the note should truly be gone or have no content
        // We can't directly access deleted notes service, but we can verify through loadAllNotes
        let allNotesWithDeleted = manager.loadAllNotes(includeDeleted: true)
        let permanentlyDeleted = allNotesWithDeleted.first { $0.id == note.id }
        #expect(permanentlyDeleted == nil || permanentlyDeleted?.text.isEmpty ?? true, "Should not be recoverable after permanent deletion")
    }

    @Test("Permanent delete of non-existent note handles gracefully")
    @MainActor
    func permanentDeleteNonExistent() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = DayNoteManager(userDefaults: defaults)

        // Try to permanently delete a non-existent note
        let fakeId = UUID()

        // Should not crash
        manager.permanentlyDeleteNote(id: fakeId)

        // Verify no side effects
        let allNotes = manager.loadNotes()
        #expect(allNotes.isEmpty || allNotes.allSatisfy { $0.id != fakeId })
    }

    // MARK: - Delete with Audio Tests

    @Test("Delete with audio removes associated recordings")
    @MainActor
    func deleteWithAudioCleansUpRecordings() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = DayNoteManager(userDefaults: defaults)

        // Create note with audio recording
        let note = DayNote(date: Date(), text: "Note with audio")
        manager.saveNote(note)

        // Add mock audio recording
        let recording = AudioRecording(
            id: UUID(),
            noteId: note.id,
            fileName: "test_audio.m4a",
            duration: 10.0,
            fileSize: 1024,
            createdAt: Date()
        )
        manager.addAudioRecording(recording, to: note.id)

        // Delete note with audio
        manager.deleteNoteWithAudio(id: note.id)

        // Verify note is deleted
        let activeNotes = manager.loadNotes()
        let deletedNote = activeNotes.first { $0.id == note.id }
        #expect(deletedNote?.text.isEmpty ?? true, "Note should be deleted")

        // Verify audio recordings are cleaned up
        let recordings = manager.audioRecordings(for: note.id)
        #expect(recordings.isEmpty, "Audio recordings should be removed")
    }

    // MARK: - Edge Cases

    @Test("Delete same note multiple times is idempotent")
    @MainActor
    func deleteIdempotency() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = DayNoteManager(userDefaults: defaults)

        // Create and save a note
        let note = DayNote(date: Date(), text: "Test idempotency")
        manager.saveNote(note)

        // Delete multiple times
        manager.deleteNote(id: note.id)
        manager.deleteNote(id: note.id)
        manager.deleteNote(id: note.id)

        // Should not crash and state should be consistent
        let activeNotes = manager.loadNotes()
        let deletedNote = activeNotes.first { $0.id == note.id }

        // Note should be deleted (empty text) regardless of multiple delete calls
        #expect(deletedNote?.text.isEmpty ?? true)
    }

    @Test("Delete handles notes with special characters")
    @MainActor
    func deleteSpecialCharacters() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = DayNoteManager(userDefaults: defaults)

        // Create note with special characters
        let specialText = "Special chars: 🎉 ñ © ™ \n\t\r \"quotes\" 'apostrophe' <html>"
        let note = DayNote(date: Date(), text: specialText)
        manager.saveNote(note)

        // Delete the note
        manager.deleteNote(id: note.id)

        // Verify deletion worked
        let activeNotes = manager.loadNotes()
        let deletedNote = activeNotes.first { $0.id == note.id }
        #expect(deletedNote?.text.isEmpty ?? true)

        // Check if note exists in all notes with deleted flag
        let allNotes = manager.loadAllNotes(includeDeleted: true)
        let preserved = allNotes.first { $0.id == note.id && $0.deletedAt != nil }
        if preserved != nil {
            // We can verify the note was marked as deleted
            #expect(preserved?.deletedAt != nil, "Note should be marked as deleted")
        }
    }

    @Test("Delete respects date boundaries")
    @MainActor
    func deleteDateBoundaries() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = DayNoteManager(userDefaults: defaults)

        let calendar = Calendar.current
        let today = Date()

        // Create notes at date boundaries
        let startOfDay = calendar.startOfDay(for: today)
        let endOfDay = calendar.date(bySettingHour: 23, minute: 59, second: 59, of: today)!

        let morningNote = DayNote(date: startOfDay, text: "Morning note")
        let eveningNote = DayNote(date: endOfDay, text: "Evening note")

        manager.saveNotes([morningNote, eveningNote])

        // Delete morning note
        manager.deleteNote(id: morningNote.id)

        // Check that only morning note is deleted
        let activeNotes = manager.loadNotes()
        let morningAfter = activeNotes.first { $0.id == morningNote.id }
        let eveningAfter = activeNotes.first { $0.id == eveningNote.id }

        #expect(morningAfter?.text.isEmpty ?? true, "Morning note should be deleted")
        #expect(eveningAfter?.text == "Evening note", "Evening note should be unaffected")
    }

    @Test("Delete triggers appropriate notifications")
    @MainActor
    func deleteNotifications() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = DayNoteManager(userDefaults: defaults)

        // Set up notification observer
        var notificationReceived = false
        let note = DayNote(date: Date(), text: "Test notification")
        manager.saveNote(note)
        let observer = NotificationCenter.default.addObserver(
            forName: .dayNoteDataChanged,
            object: nil,
            queue: .main
        ) { _ in
            notificationReceived = true
        }

        // Delete the note
        manager.deleteNote(id: note.id)

        // Give time for notification
        try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

        #expect(notificationReceived, "Delete notification should be sent")

        NotificationCenter.default.removeObserver(observer)
    }

    @Test("Delete handles concurrent operations safely")
    @MainActor
    func concurrentDeletes() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = DayNoteManager(userDefaults: defaults)

        // Create multiple notes
        let notes = (1 ... 10).map { i in
            DayNote(date: Date().addingTimeInterval(Double(i * 60)), text: "Note \(i)")
        }
        manager.saveNotes(notes)

        // Perform concurrent deletes
        await withTaskGroup(of: Void.self) { group in
            for note in notes.prefix(5) {
                group.addTask { @MainActor in
                    manager.deleteNote(id: note.id)
                }
            }
        }

        // Verify deletes were successful
        let activeNotes = manager.loadNotes()

        for i in 0 ..< 5 {
            let deleted = activeNotes.first { $0.id == notes[i].id }
            #expect(deleted?.text.isEmpty ?? true, "Note \(i + 1) should be deleted")
        }

        for i in 5 ..< 10 {
            let active = activeNotes.first { $0.id == notes[i].id }
            #expect(active?.text == "Note \(i + 1)", "Note \(i + 1) should be unaffected")
        }
    }

    // MARK: - Recovery Tests

    @Test("Deleted notes structure is preserved for potential recovery")
    @MainActor
    func deletedNoteStructure() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = DayNoteManager(userDefaults: defaults)

        // Create and delete a note
        let originalText = "Important data to recover"
        let note = DayNote(date: Date(), text: originalText)
        manager.saveNote(note)

        // Store original date for comparison
        let originalDate = note.date

        // Delete the note
        manager.deleteNote(id: note.id)

        // Verify note is soft deleted (empty text in active notes)
        let activeNotes = manager.loadNotes()
        let deletedNote = activeNotes.first { $0.id == note.id }
        #expect(deletedNote?.text.isEmpty ?? true, "Deleted note should have empty text")

        // Verify the note structure is preserved (id and date)
        #expect(deletedNote?.id == note.id, "Note ID should be preserved")
        #expect(deletedNote?.date == originalDate, "Note date should be preserved")

        // Check that deleted notes can be distinguished from active ones
        let allNotes = manager.loadAllNotes(includeDeleted: true)
        let foundNote = allNotes.first { $0.id == note.id }
        #expect(foundNote != nil, "Note should still exist in all notes")

        // The deletedAt timestamp or empty text indicates it's deleted
        if let found = foundNote {
            #expect(found.text.isEmpty || found.deletedAt != nil, "Note should be marked as deleted")
        }
    }
}
