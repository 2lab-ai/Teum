import Foundation
import TeumApple
import TeumCore
import WidgetKit

extension WidgetCenter: @retroactive WidgetReloader {}

/// The notes screens observe. Every change goes through the one store (`NoteStore`, TeumApple)
/// with the shared rules (`NoteBook`, TeumCore); this class only publishes the result, tells the
/// sync queue and keeps audio metadata next to the notes.
///
/// When the stored notes cannot be read, `storageError` is set and every edit is refused, so an
/// empty list is never saved over notes that are still on disk.
@MainActor
public class DayNoteManager: ObservableObject, DayNoteProviding {
    /// Visible notes (`DayNote.isVisible`), storage order.
    @Published public var notes: [DayNote] = []
    /// Why the stored notes cannot be read or written right now; nil when they can.
    @Published public private(set) var storageError: String?
    /// Counts storage failures, so the root view can show the error again when another edit is refused.
    @Published public private(set) var storageFailures = 0

    private let store: NoteStore
    private let reloader: WidgetReloader
    private let audioMetadataService: IAudioMetadataService
    private let noteExporter: NoteExporter
    private let grid: () -> TimeGrid
    /// The GitHub sync queue every saved, deleted and restored note goes to; nil in tests.
    private let syncScheduler: NoteSyncScheduling?

    public init(
        userDefaults: UserDefaults = UserDefaults.appGroup ?? UserDefaults.standard,
        widgetReloader: WidgetReloader = WidgetCenter.shared,
        audioMetadataService: AudioMetadataService? = nil,
        syncScheduler: NoteSyncScheduling? = nil,
        grid: @escaping () -> TimeGrid = { .onThisDevice }
    ) {
        store = NoteStore(defaults: userDefaults)
        reloader = widgetReloader
        self.syncScheduler = syncScheduler
        let audio = audioMetadataService ?? AudioMetadataService(userDefaults: userDefaults)
        self.audioMetadataService = audio
        self.grid = grid
        noteExporter = NoteExporter(logger: nil, zipArchiver: nil, audioMetadataService: audio, mediaManager: nil)
        if let book = read() { notes = book.visible }
    }

    // MARK: - Store access

    /// The stored notes, or nil (with `storageError` set) when they cannot be read.
    private func read() -> NoteBook? {
        do {
            let book = try store.load()
            // Assign only on change: every @Published assignment redraws all observing views, and
            // views read notes while drawing.
            if storageError != nil { storageError = nil }
            return book
        } catch {
            fail(error)
            return nil
        }
    }

    /// Loads, changes, saves and publishes. nil when the store cannot be read or written; then
    /// nothing is saved.
    @discardableResult
    private func edit<T>(_ change: (inout NoteBook) -> T) -> T? {
        guard var book = read() else { return nil }
        let result = change(&book)
        do {
            try store.save(book)
        } catch {
            fail(error)
            return nil
        }
        if notes != book.visible { notes = book.visible }
        reloader.reloadAllTimelines()
        NotificationCenter.default.post(name: .dayNoteDataChanged, object: nil)
        return result
    }

    private func fail(_ error: Error) {
        storageError = error.localizedDescription
        storageFailures += 1
        MonoLogger.general.error("Note store: \(error.localizedDescription)")
    }

    // MARK: - Reading

    /// Visible notes, re-read from the store (widgets and other writers may have changed it).
    public func loadNotes() -> [DayNote] {
        guard let book = read() else { return notes }
        if notes != book.visible { notes = book.visible }
        return book.visible
    }

    /// Notes not in the trash; with `includeDeleted`, every note.
    func loadAllNotes(includeDeleted: Bool) -> [DayNote] {
        guard let book = read() else { return [] }
        return includeDeleted ? book.notes : book.notes.filter { !$0.isDeleted }
    }

    /// Notes not in the trash (sync: what may be backed up).
    public func loadAllNotes() -> [DayNote] {
        loadAllNotes(includeDeleted: false)
    }

    func loadDeletedNotes() -> [DayNote] {
        read()?.trash ?? []
    }

    func notes(for date: Date) -> [DayNote] {
        let grid = grid()
        return loadNotes().filter { grid.isSameDay($0.date, date) }
    }

    func note(for date: Date) -> DayNote? {
        notes(for: date).first
    }

    public func loadNote(withId id: UUID) -> DayNote? {
        loadNotes().first { $0.id == id }
    }

    /// The time of the first visible note on `date`'s day (used by the streak calendar).
    func firstNoteDate(for date: Date) -> Date? {
        notes(for: date).first?.date
    }

    // MARK: - Saving

    /// False when the store refused the note (`storageError` says why; the root view shows it).
    @discardableResult
    func saveNote(_ note: DayNote) -> Bool {
        guard let change = edit({ $0.save(note) }) else { return false }
        if case .added = change {
            syncScheduler?.processSaveNote(note, isNew: true)
        } else {
            syncScheduler?.processSaveNote(note, isNew: false)
        }
        return true
    }

    /// Replaces every stored note. `suppressSyncQueue` for a restore, which must not re-upload
    /// what it just downloaded.
    func saveNotes(_ newNotes: [DayNote], suppressSyncQueue: Bool = false) {
        guard let previous = edit({ book -> [DayNote] in
            let previous = book.notes
            book = NoteBook(notes: newNotes)
            return previous
        }) else { return }
        if !suppressSyncQueue {
            syncScheduler?.processSaveNotes(newNotes, previousNotes: previous)
        }
    }

    public func restoreSnapshot() throws -> NoteBook { try store.load() }

    /// Preserve edits made while files were downloading. A storage failure must
    /// reach the caller before the UI records a successful synchronization.
    public func replaceAllNotes(with notes: [DayNote], ifUnchanged snapshot: NoteBook) throws {
        guard try store.load() == snapshot else { throw RestoreBatch.Failure.localChanges }
        let book = NoteBook(notes: notes)
        do {
            try store.save(book)
        } catch {
            fail(error)
            throw error
        }
        storageError = nil
        if self.notes != book.visible { self.notes = book.visible }
        reloader.reloadAllTimelines()
        NotificationCenter.default.post(name: .dayNoteDataChanged, object: nil)
    }

    // MARK: - Trash

    /// Moves a note to the trash for `NoteBook.trashRetentionDays` days.
    func deleteNote(id: UUID) {
        guard edit({ $0.moveToTrash(id: id, at: Date()) }) == true else { return }
        syncScheduler?.processDeleteNote(id)
    }

    func deleteNote(_ note: DayNote) {
        deleteNote(id: note.id)
    }

    func restoreNote(id: UUID) {
        guard let restored = edit({ book -> DayNote? in
            book.restore(id: id) ? book.note(id: id) : nil
        }), let restored else { return }
        syncScheduler?.processRestoreNote(restored)
    }

    /// Removes a note for good, with the recordings no other note links.
    public func permanentlyDeleteNote(id: UUID) {
        guard let orphaned = edit({ book -> [UUID]? in
            book.remove(id: id).map { book.orphanedRecordings(of: [$0]) }
        }), let orphaned else { return }
        deleteRecordings(orphaned)
        syncScheduler?.processDeleteNote(id)
    }

    /// Removes notes in the trash longer than `NoteBook.trashRetentionDays`, with the recordings
    /// no other note links.
    func cleanupOldDeletedNotes() {
        guard let orphaned = edit({ book in book.orphanedRecordings(of: book.purgeTrash(now: Date())) }) else { return }
        deleteRecordings(orphaned)
    }

    /// Removes every note in the trash, with the recordings no other note links.
    func emptyTrash() {
        guard let (removed, orphaned) = edit({ book -> ([DayNote], [UUID]) in
            let removed = book.emptyTrash()
            return (removed, book.orphanedRecordings(of: removed))
        }) else { return }
        deleteRecordings(orphaned)
        for note in removed {
            syncScheduler?.processDeleteNote(note.id)
        }
    }

    private func deleteRecordings(_ ids: [UUID]) {
        for id in ids {
            audioMetadataService.deleteRecording(id)
        }
    }
}

// MARK: - Import/Export

#if !EXTENSION
    public extension DayNoteManager {
        /// Saves imported notes; a note already stored is decided by `strategy` (`NoteBook.importNotes`).
        @discardableResult
        func importNotes(
            _ importedNotes: [DayNote],
            strategy: ImportOptions.DuplicateStrategy = .skip
        ) async throws -> NoteBook.ImportSummary {
            guard let (summary, previous, current) = edit({ book -> (NoteBook.ImportSummary, [DayNote], [DayNote]) in
                let previous = book.notes
                let summary = book.importNotes(importedNotes, duplicates: strategy)
                return (summary, previous, book.notes)
            }) else {
                throw StoreError.unwritable(storageError ?? "unknown")
            }
            // Imported notes are new to the backup: queue the added, replaced and merged ones.
            syncScheduler?.processSaveNotes(current, previousNotes: previous)
            MonoLogger.general.info(
                "Import: \(summary.added) added, \(summary.replaced) replaced, \(summary.merged) merged, \(summary.skipped) skipped"
            )
            return summary
        }

        func exportNotes(format: NoteExporter.ExportFormat = .json, includeDeleted: Bool = false) throws -> Data {
            try noteExporter.export(notes: loadAllNotes(includeDeleted: includeDeleted), format: format, includeStatistics: true)
        }

        func exportNotesEnhanced(includeDeleted: Bool = false) throws -> Data {
            try noteExporter.exportEnhanced(
                notes: loadAllNotes(includeDeleted: includeDeleted),
                includeAudioMetadata: true,
                includeMediaMetadata: true,
                includeStatistics: true
            )
        }

        /// Writes every note (trash included) to Documents before an import.
        func createImportBackup() throws -> URL {
            let backupData = try exportNotesEnhanced(includeDeleted: true)
            let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            let backupURL = documentsPath.appendingPathComponent("backup_\(Date().timeIntervalSince1970).json")
            try backupData.write(to: backupURL)
            return backupURL
        }
    }
#endif

// MARK: - Audio recordings

extension DayNoteManager {
    /// Links a recording to a note (once) and stores its metadata.
    public func addAudioRecording(_ recording: AudioRecording, to noteId: UUID) {
        let linked = edit { book -> Bool in
            guard var note = book.note(id: noteId) else { return false }
            if note.audioRecordingIds?.contains(recording.id) != true {
                note.audioRecordingIds = (note.audioRecordingIds ?? []) + [recording.id]
                book.save(note)
            }
            return true
        }
        guard linked == true else {
            MonoLogger.general.error("Audio recording \(recording.id): note \(noteId) not found")
            return
        }
        audioMetadataService.saveRecording(recording)
    }

    /// Metadata for a recording whose note does not exist yet.
    func saveAudioRecordingDirectly(_ recording: AudioRecording) {
        audioMetadataService.saveRecording(recording)
    }

    public func loadAudioRecordings() -> [AudioRecording] {
        audioMetadataService.loadAllRecordings()
    }

    /// The recordings of a note, also when it is in the trash.
    public func audioRecordings(for noteId: UUID) -> [AudioRecording] {
        guard let ids = read()?.note(id: noteId)?.audioRecordingIds else { return [] }
        return audioMetadataService.loadRecordings(ids: ids)
    }

    func deleteAudioRecording(_ recordingId: UUID, from noteId: UUID) {
        edit { book in
            guard var note = book.note(id: noteId) else { return }
            note.audioRecordingIds?.removeAll { $0 == recordingId }
            book.save(note)
        }
        audioMetadataService.deleteRecording(recordingId)
    }

    /// Moves a note to the trash after deleting its recordings.
    func deleteNoteWithAudio(id: UUID) {
        for recording in audioRecordings(for: id) {
            deleteAudioRecording(recording.id, from: id)
        }
        deleteNote(id: id)
    }
}

// MARK: - Restore (DayNoteProviding)

extension DayNoteManager {
    /// Saves a restored note without enqueueing an upload.
    public func importNote(_ note: DayNote) async throws {
        guard edit({ $0.save(note) }) != nil else {
            throw StoreError.unwritable(storageError ?? "unknown")
        }
    }

    /// Links a restored recording to its note — also a note that has no text yet.
    public func registerAudioRecording(_ recording: AudioRecording, for noteId: UUID) async {
        let found = edit { book -> Bool in
            guard var note = book.note(id: noteId) else { return false }
            if note.audioRecordingIds?.contains(recording.id) != true {
                note.audioRecordingIds = (note.audioRecordingIds ?? []) + [recording.id]
            }
            if recording.transcription?.isEmpty == false {
                note.transcriptionStatus = .completed
            }
            book.save(note)
            return true
        }
        if found == false {
            MonoLogger.sync.warning("Note \(noteId) not found for audio registration")
        }
    }

    /// Links a restored media attachment to its note.
    public func registerMediaAttachment(_ attachment: MediaAttachment, for noteId: UUID) async {
        let found = edit { book -> Bool in
            guard var note = book.note(id: noteId) else { return false }
            if note.mediaAttachmentIds?.contains(attachment.id) != true {
                note.mediaAttachmentIds = (note.mediaAttachmentIds ?? []) + [attachment.id]
                book.save(note)
            }
            return true
        }
        if found == false {
            MonoLogger.sync.warning("Note \(noteId) not found for media registration")
        }
    }

    public func clearCache() async {}

    public func updateWidgets() async {
        reloader.reloadAllTimelines()
    }
}
