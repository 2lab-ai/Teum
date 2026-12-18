import Foundation
import TeumNative

/// All of a user's notes and the rules for changing them — saving, the 30-day trash and importing
/// (`.prd/01-spec.md` §3.1 "노트"). A value: the platform store loads it, applies one of these
/// changes and saves it back, so every platform changes notes the same way.
public struct NoteBook: Equatable, Sendable {
    /// Notes in the trash longer than this are removed for good (`.prd/01-spec.md` §3.1).
    public static let trashRetentionDays = Int(teum_trash_days())

    /// Every note, including the ones in the trash, in storage order.
    public private(set) var notes: [DayNote]

    public init(notes: [DayNote] = []) {
        self.notes = notes
    }

    // MARK: Reading

    /// What the app shows: not in the trash and with content (`DayNote.isVisible`).
    public var visible: [DayNote] { notes.filter(\.isVisible) }

    /// Notes in the trash.
    public var trash: [DayNote] { notes.filter(\.isDeleted) }

    public func note(id: UUID) -> DayNote? {
        notes.first { $0.id == id }
    }

    // MARK: Saving

    public enum Change: Equatable, Sendable {
        case added
        case updated(previous: DayNote)
    }

    /// Adds `note`, or replaces the note with the same id.
    @discardableResult
    public mutating func save(_ note: DayNote) -> Change {
        if let index = notes.firstIndex(where: { $0.id == note.id }) {
            let previous = notes[index]
            notes[index] = note
            return .updated(previous: previous)
        }
        notes.append(note)
        return .added
    }

    // MARK: Trash

    /// Moves a note to the trash; its content stays until it is purged. False when there is no such note.
    @discardableResult
    public mutating func moveToTrash(id: UUID, at date: Date) -> Bool {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return false }
        notes[index].deletedAt = date
        return true
    }

    /// Takes a note out of the trash. False when there is no such note.
    @discardableResult
    public mutating func restore(id: UUID) -> Bool {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return false }
        notes[index].deletedAt = nil
        return true
    }

    /// Removes a note for good, wherever it is. Returns it, nil when there is no such note.
    @discardableResult
    public mutating func remove(id: UUID) -> DayNote? {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return nil }
        return notes.remove(at: index)
    }

    /// Removes the notes that have been in the trash longer than `trashRetentionDays` days.
    /// Returns the removed notes.
    @discardableResult
    public mutating func purgeTrash(now: Date) -> [DayNote] {
        removeAll { note in
            guard let deletedAt = note.deletedAt else { return false }
            return teum_should_purge(deletedAt.timeIntervalSince1970, now.timeIntervalSince1970) != 0
        }
    }

    /// Removes every note in the trash. Returns the removed notes.
    @discardableResult
    public mutating func emptyTrash() -> [DayNote] {
        removeAll(where: \.isDeleted)
    }

    /// Recording ids of `removed` notes that no note left in this book still links — the audio
    /// that may be deleted with them. Two notes can share a recording (an import with
    /// `createNew` copies the links), and that recording stays while either note exists.
    public func orphanedRecordings(of removed: [DayNote]) -> [UUID] {
        let stillLinked = Set(notes.flatMap { $0.audioRecordingIds ?? [] })
        var seen = Set<UUID>()
        return removed.flatMap { $0.audioRecordingIds ?? [] }.filter { !stillLinked.contains($0) && seen.insert($0).inserted }
    }

    private mutating func removeAll(where shouldRemove: (DayNote) -> Bool) -> [DayNote] {
        let removed = notes.filter(shouldRemove)
        notes.removeAll(where: shouldRemove)
        return removed
    }

    // MARK: Import

    public struct ImportSummary: Equatable, Sendable {
        public var added = 0
        public var replaced = 0
        public var merged = 0
        public var skipped = 0
    }

    /// Adds imported notes. A note whose id is new is added as it is (in the trash if it was
    /// there). For an id that already exists, `strategy` decides:
    /// - `skip`: keep the existing note.
    /// - `replace`: the imported note replaces it.
    /// - `createNew`: the imported note is added under a new id.
    /// - `merge`: the existing note keeps its id, date and trash state; the imported text is
    ///   appended after a separator line.
    @discardableResult
    public mutating func importNotes(
        _ imported: [DayNote],
        duplicates strategy: ImportOptions.DuplicateStrategy,
        newID: () -> UUID = UUID.init
    ) -> ImportSummary {
        var summary = ImportSummary()
        for note in imported {
            guard let index = notes.firstIndex(where: { $0.id == note.id }) else {
                notes.append(note)
                summary.added += 1
                continue
            }
            switch strategy {
            case .skip:
                summary.skipped += 1
            case .replace:
                notes[index] = note
                summary.replaced += 1
            case .createNew:
                notes.append(DayNote(
                    id: newID(),
                    date: note.date,
                    text: note.text,
                    audioRecordingIds: note.audioRecordingIds,
                    transcriptionStatus: note.transcriptionStatus,
                    mediaAttachmentIds: note.mediaAttachmentIds,
                    mediaAttachments: note.mediaAttachments,
                    deletedAt: note.deletedAt
                ))
                summary.added += 1
            case .merge:
                notes[index].text += Self.mergeSeparator + note.text
                summary.merged += 1
            }
        }
        return summary
    }

    /// Put between the existing and the imported text by the `merge` import.
    public static let mergeSeparator = "\n\n--- Imported ---\n\n"
}
