import Foundation
import TeumCore

/// The one note store on Apple devices (`.prd/02-architecture.md`): `[DayNote]` JSON under
/// `SharedDataKey.dayNotes` in the App Group. The app writes it; widgets read it.
///
/// Reading never pretends: stored data that cannot be decoded is an error (`StoreError`), not an
/// empty list, so nobody saves an empty book over notes that are still on disk.
public final class NoteStore: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .appGroup ?? .standard) {
        self.defaults = defaults
    }

    /// Every stored note, trash included. Empty when nothing has been stored yet.
    public func load() throws -> NoteBook {
        guard let data = defaults.data(forKey: SharedDataKey.dayNotes) else { return NoteBook() }
        do {
            return try NoteBook(notes: JSONDecoder().decode([DayNote].self, from: data))
        } catch {
            throw StoreError.unreadable(String(describing: error))
        }
    }

    public func save(_ book: NoteBook) throws {
        do {
            try defaults.set(JSONEncoder().encode(book.notes), forKey: SharedDataKey.dayNotes)
        } catch {
            throw StoreError.unwritable(String(describing: error))
        }
    }

    /// Loads, applies `change` and saves — the way every edit goes through the store.
    @discardableResult
    public func update<T>(_ change: (inout NoteBook) throws -> T) throws -> T {
        var book = try load()
        let result = try change(&book)
        try save(book)
        return result
    }
}

extension NoteStore: INoteRepository {
    public func getNote(by id: UUID) async throws -> DayNote? {
        try load().note(id: id)
    }

    @discardableResult
    public func save(_ note: DayNote) async throws -> DayNote {
        try update { $0.save(note) }
        return note
    }
}
