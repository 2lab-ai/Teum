#if !EXTENSION
import Foundation

/// A revision token for one changed note. The note store owns the only local
/// copy of its contents. Older payload / retry fields are ignored on decode.
public struct SyncQueueItem: Codable, Equatable, Identifiable {
    public enum OperationType: String, Codable {
        case create, update, delete, bulkSync
    }

    public let id: UUID
    public let noteId: UUID
    public let operation: OperationType
    public let timestamp: Date

    public init(noteId: UUID, operation: OperationType) {
        id = UUID()
        self.noteId = noteId
        self.operation = operation
        timestamp = Date()
    }
}
#endif
