import Foundation

/// What the media use case needs from the note store: one note by id, and saving one note.
/// Implemented by `NoteStore` (TeumApple), the one note store.
public protocol INoteRepository {
    func getNote(by id: UUID) async throws -> DayNote?
    @discardableResult
    func save(_ note: DayNote) async throws -> DayNote
}
