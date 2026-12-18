#if !EXTENSION
import Foundation
import TeumCore

/// The scheduler owns the only debounce. Save the identifier immediately so a
/// background transition or process exit cannot swallow the last edit.
@MainActor
public final class SyncQueueObserver {
    let queue: SyncQueueManager
    public init(queueManager: SyncQueueManager) { queue = queueManager }
}

@MainActor
public final class NoteSyncCoordinator: NoteSyncScheduling {
    private let queue: SyncQueueManager
    public init(observer: SyncQueueObserver) { queue = observer.queue }

    public func processSaveNote(_ note: DayNote, isNew: Bool) {
        queue.enqueue(SyncQueueItem(noteId: note.id, operation: note.isVisible ? (isNew ? .create : .update) : .delete))
    }

    public func processSaveNotes(_ notes: [DayNote], previousNotes: [DayNote]) {
        var old = Dictionary(previousNotes.filter(\.isVisible).map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        var changes = [SyncQueueItem]()
        for note in notes where note.isVisible {
            let previous = old.removeValue(forKey: note.id)
            if previous != note {
                changes.append(SyncQueueItem(noteId: note.id, operation: previous == nil ? .create : .update))
            }
        }
        changes += old.keys.map { SyncQueueItem(noteId: $0, operation: .delete) }
        queue.enqueueBatch(changes)
    }

    public func processDeleteNote(_ noteId: UUID) {
        queue.enqueue(SyncQueueItem(noteId: noteId, operation: .delete))
    }

    public func processRestoreNote(_ note: DayNote) {
        processSaveNote(note, isNew: false)
    }
}
#endif
