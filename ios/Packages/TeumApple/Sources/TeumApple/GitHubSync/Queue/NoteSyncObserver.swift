#if os(iOS) && !EXTENSION
    import Combine
    import TeumCore
    import Foundation

    /// Protocol for observing note changes and triggering sync operations
    public protocol NoteSyncObserver: AnyObject {
        /// Called when a note is created or updated
        func noteDidChange(_ note: TeumCore.DayNote, changeType: NoteChangeType)

        /// Called when a note is deleted
        func noteDidDelete(_ noteId: UUID)

        /// Called when multiple notes are changed in batch
        func notesDidChangeBatch(_ notes: [TeumCore.DayNote], changeType: NoteChangeType)
    }

    /// Types of note changes
    public enum NoteChangeType {
        case created
        case updated
        case restored
    }

    /// Concrete implementation of NoteSyncObserver that manages sync queue
    public final class SyncQueueObserver: NoteSyncObserver {
        // MARK: - Properties

        private let queueManager: SyncQueueManager
        private var pendingChanges: [UUID: (note: TeumCore.DayNote, type: NoteChangeType, timestamp: Date)] = [:]
        private let debounceQueue = DispatchQueue(label: "mono.syncqueue.debounce", qos: .utility)
        private var debounceWorkItem: DispatchWorkItem?
        private let debounceInterval: TimeInterval
        private let observerLock = NSLock()

        // MARK: - Initialization

        public init(
            queueManager: SyncQueueManager,
            debounceInterval: TimeInterval = 1.0
        ) {
            self.queueManager = queueManager
            self.debounceInterval = debounceInterval
        }

        // MARK: - NoteSyncObserver Protocol

        public func noteDidChange(_ note: TeumCore.DayNote, changeType: NoteChangeType) {
            observerLock.lock()
            defer { observerLock.unlock() }

            // Store the pending change
            pendingChanges[note.id] = (note: note, type: changeType, timestamp: Date())

            // Cancel existing debounce timer
            debounceWorkItem?.cancel()

            // Create new debounce timer
            let workItem = DispatchWorkItem { [weak self] in
                self?.processPendingChanges()
            }
            debounceWorkItem = workItem

            // Schedule processing after debounce interval
            debounceQueue.asyncAfter(deadline: .now() + debounceInterval, execute: workItem)
        }

        public func noteDidDelete(_ noteId: UUID) {
            observerLock.lock()
            defer { observerLock.unlock() }

            // Remove any pending changes for this note
            pendingChanges.removeValue(forKey: noteId)

            // Create delete queue item immediately (no debouncing for deletes)
            let deleteItem = SyncQueueItem(
                noteId: noteId,
                operation: .delete,
                priority: .high // Deletes get high priority
            )

            // Enqueue immediately
            queueManager.enqueue(deleteItem)

            // Log: Enqueued delete operation for note
        }

        public func notesDidChangeBatch(_ notes: [TeumCore.DayNote], changeType: NoteChangeType) {
            observerLock.lock()
            defer { observerLock.unlock() }

            // Store all pending changes
            for note in notes {
                pendingChanges[note.id] = (note: note, type: changeType, timestamp: Date())
            }

            // Cancel existing debounce timer
            debounceWorkItem?.cancel()

            // Create new debounce timer
            let workItem = DispatchWorkItem { [weak self] in
                self?.processPendingChanges()
            }
            debounceWorkItem = workItem

            // Schedule processing after debounce interval
            debounceQueue.asyncAfter(deadline: .now() + debounceInterval, execute: workItem)
        }

        // MARK: - Private Methods

        private func processPendingChanges() {
            observerLock.lock()
            let changesToProcess = pendingChanges
            pendingChanges.removeAll()
            observerLock.unlock()

            guard !changesToProcess.isEmpty else { return }

            var itemsToEnqueue: [SyncQueueItem] = []

            for (noteId, change) in changesToProcess {
                let operation: SyncQueueItem.OperationType
                let priority: SyncQueueItem.Priority

                switch change.type {
                case .created:
                    operation = .create
                    priority = .normal
                case .updated:
                    operation = .update
                    priority = .normal
                case .restored:
                    operation = .update // Treat restore as update
                    priority = .high // Higher priority for restores
                }

                // Create payload with note data
                let payload: Data?
                do {
                    payload = try JSONEncoder().encode(change.note)
                } catch {
                    MonoLogger.sync.error("❌ Failed to encode note payload: \(error)")
                    payload = nil
                }

                let queueItem = SyncQueueItem(
                    noteId: noteId,
                    operation: operation,
                    timestamp: change.timestamp,
                    priority: priority,
                    payload: payload
                )

                itemsToEnqueue.append(queueItem)
            }

            // Batch enqueue all items
            if !itemsToEnqueue.isEmpty {
                queueManager.enqueueBatch(itemsToEnqueue)

                // Log: Enqueued sync operations after debouncing

                // Log operation summary
                let createCount = itemsToEnqueue.filter { $0.operation == .create }.count
                let updateCount = itemsToEnqueue.filter { $0.operation == .update }.count
                if createCount > 0 {
                    // Log: create operations
                }
                if updateCount > 0 {
                    // Log: update operations
                }
            }
        }

        /// Clear all pending changes (useful for cleanup)
        public func clearPendingChanges() {
            observerLock.lock()
            defer { observerLock.unlock() }

            debounceWorkItem?.cancel()
            pendingChanges.removeAll()
        }

        /// Get count of pending changes
        public var pendingChangeCount: Int {
            observerLock.lock()
            defer { observerLock.unlock() }

            return pendingChanges.count
        }
    }

    // MARK: - DayNoteManager Extension Helper

    /// Helper class to bridge DayNoteManager with SyncQueueObserver.
    /// Conforms to `Application.NoteSyncScheduling` so `DayNoteManager` depends on the seam, not this type.
    @MainActor
    public final class NoteSyncCoordinator: NoteSyncScheduling {
        private let observer: NoteSyncObserver
        private var lastKnownNotes: Set<UUID> = []

        public init(observer: NoteSyncObserver) {
            self.observer = observer
        }

        /// Process a note save operation
        public func processSaveNote(_ note: TeumCore.DayNote, isNew: Bool) {
            let changeType: NoteChangeType = isNew ? .created : .updated
            observer.noteDidChange(note, changeType: changeType)
            lastKnownNotes.insert(note.id)
        }

        /// Process a batch save operation
        public func processSaveNotes(_ notes: [TeumCore.DayNote], previousNotes: [TeumCore.DayNote]) {
            var changes: [(note: TeumCore.DayNote, type: NoteChangeType)] = []

            let previousIds = Set(previousNotes.map(\.id))
            let currentIds = Set(notes.map(\.id))

            for note in notes {
                // Skip deleted notes
                guard note.deletedAt == nil else { continue }

                if !previousIds.contains(note.id) {
                    // New note
                    changes.append((note: note, type: .created))
                } else if let previousNote = previousNotes.first(where: { $0.id == note.id }) {
                    // Check if note was modified
                    if note != previousNote {
                        changes.append((note: note, type: .updated))
                    }
                }
            }

            // Process all changes
            if !changes.isEmpty {
                if changes.count == 1 {
                    observer.noteDidChange(changes[0].note, changeType: changes[0].type)
                } else {
                    // Group by change type for batch processing
                    let creates = changes.filter { $0.type == .created }.map(\.note)
                    let updates = changes.filter { $0.type == .updated }.map(\.note)

                    if !creates.isEmpty {
                        observer.notesDidChangeBatch(creates, changeType: .created)
                    }
                    if !updates.isEmpty {
                        observer.notesDidChangeBatch(updates, changeType: .updated)
                    }
                }
            }

            // Update known notes
            lastKnownNotes = currentIds
        }

        /// Process a note deletion
        public func processDeleteNote(_ noteId: UUID) {
            observer.noteDidDelete(noteId)
            lastKnownNotes.remove(noteId)
        }

        /// Process a note restoration
        public func processRestoreNote(_ note: TeumCore.DayNote) {
            observer.noteDidChange(note, changeType: .restored)
            lastKnownNotes.insert(note.id)
        }
    }

#endif
