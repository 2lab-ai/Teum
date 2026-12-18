import Foundation

/// Seam between note persistence (`DayNoteManager`) and the GitHub-sync queue.
///
/// `DayNoteManager` depends on this protocol — not on the concrete sync-queue types — so note
/// persistence carries no compile-time dependency on the sync cluster. The concrete implementation
/// (`NoteSyncCoordinator`) is injected via DI. Declared in TeumCore so both the app-side
/// `DayNoteManager` and the sync cluster can reference it.
/// Target placement: `.prd/02-architecture.md` §3.
@MainActor
public protocol NoteSyncScheduling {
    /// A single note was created or updated.
    func processSaveNote(_ note: DayNote, isNew: Bool)

    /// A batch of notes was saved; `previousNotes` is the prior state used to diff changes.
    func processSaveNotes(_ notes: [DayNote], previousNotes: [DayNote])

    /// A note was deleted.
    func processDeleteNote(_ noteId: UUID)

    /// A soft-deleted note was restored.
    func processRestoreNote(_ note: DayNote)
}
