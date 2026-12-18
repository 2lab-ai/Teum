import Foundation

/// The note/audio/media surface the GitHub-sync cluster needs from `DayNoteManager`.
///
/// The sync cluster (in TeumApple) depends on this protocol instead of the concrete app-side
/// `DayNoteManager`, which conforms to it.
/// Target placement: `.prd/02-architecture.md` §3.
@MainActor
public protocol DayNoteProviding: AnyObject {
    // MARK: Notes

    /// Currently published (display-filtered) active notes.
    var notes: [DayNote] { get }

    /// Active notes with display filtering applied.
    func loadNotes() -> [DayNote]

    /// A single note by id (from the active set).
    func loadNote(withId id: UUID) -> DayNote?

    /// All notes (excluding deleted).
    func loadAllNotes() -> [DayNote]

    /// Replace the entire note baseline (restore path; does not enqueue sync).
    func restoreSnapshot() throws -> NoteBook
    func replaceAllNotes(with notes: [DayNote], ifUnchanged snapshot: NoteBook) throws

    // MARK: Audio

    /// Audio recordings attached to a note.
    func audioRecordings(for noteId: UUID) -> [AudioRecording]

    /// Attach an audio recording to a note.
    func addAudioRecording(_ recording: AudioRecording, to noteId: UUID)

    // MARK: Restore (async)

    /// Import a single note (restore path).
    func importNote(_ note: DayNote) async throws

    /// Register a restored audio recording with its note.
    func registerAudioRecording(_ recording: AudioRecording, for noteId: UUID) async

    /// Register a restored media attachment with its note.
    func registerMediaAttachment(_ attachment: MediaAttachment, for noteId: UUID) async

    /// Clear caches after a restore.
    func clearCache() async

    /// Reload widgets after a restore.
    func updateWidgets() async
}
