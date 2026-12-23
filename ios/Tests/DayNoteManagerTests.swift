import TeumApple
import TeumCore
import Foundation
@testable import Mono
import Testing

struct DayNoteManagerTests {
    @Test
    @MainActor
    func saveAndLoad() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = DayNoteManager(userDefaults: defaults)

        let note = DayNote(date: Date(timeIntervalSince1970: 0), text: "hello")
        manager.saveNotes([note])

        let loaded = manager.loadNotes()
        #expect(loaded.count == 1)
        #expect(loaded[0].text == "hello")
        #expect(loaded[0].charCount == 5)
    }

    @Test
    @MainActor
    func deleteNote() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = DayNoteManager(userDefaults: defaults)

        let date = Date(timeIntervalSince1970: 1000)
        let note = DayNote(date: date, text: "temp")
        manager.saveNote(note)

        manager.deleteNote(id: note.id)
        #expect(manager.loadNotes().isEmpty)
        let trash = manager.loadDeletedNotes()
        #expect(trash.map(\.id) == [note.id])
        #expect(trash.first?.text == "temp")
        #expect(trash.first?.deletedAt != nil)
    }

    final class ReloadStub: WidgetReloader {
        var reloadCallCount = 0
        func reloadAllTimelines() { reloadCallCount += 1 }
    }

    @Test
    @MainActor
    func reloadsWidgetsOnSaveAndDelete() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let stub = ReloadStub()
        let manager = DayNoteManager(userDefaults: defaults, widgetReloader: stub)

        let date = Date()
        let note = DayNote(date: date, text: "test")
        manager.saveNote(note)
        #expect(stub.reloadCallCount == 1)

        manager.deleteNote(id: note.id)
        #expect(stub.reloadCallCount == 2)
    }

    @Test
    @MainActor
    func multipleNotesPerDay() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = DayNoteManager(userDefaults: defaults)

        let date = Date(timeIntervalSince1970: 0)
        manager.saveNote(DayNote(date: date, text: "first"))
        manager.saveNote(DayNote(date: date, text: "second"))

        let notes = manager.notes(for: date)
        #expect(notes.count == 2)
    }
}
