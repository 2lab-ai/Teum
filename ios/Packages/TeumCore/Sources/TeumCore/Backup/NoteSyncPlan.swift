import Foundation

/// Digests describe only active notes. A missing entry means deletion only if it
/// was in the last successful checkpoint shared by this device and repository.
public struct NoteSyncPlan: Decodable {
    public struct Action: Decodable {
        public enum Kind: String, Decodable {
            case same, pull, push, trash, delete, conflict, absent
        }
        public let id: UUID
        public let kind: Kind
        public let copy: UUID?
    }

    public let actions: [Action]

    public static func resolve(
        base: [UUID: String], local: [UUID: String], remote: [UUID: String]
    ) throws -> NoteSyncPlan {
        func index(_ entries: [UUID: String]) throws -> String {
            let values = Dictionary(uniqueKeysWithValues: entries.map { ($0.key.uuidString, $0.value) })
            return String(decoding: try JSONEncoder().encode(values), as: UTF8.self)
        }
        let result = try TeumBridge.call("sync.plan", [
            "base": index(base), "local": index(local), "remote": index(remote),
        ])
        return try JSONDecoder().decode(Self.self, from: JSONSerialization.data(withJSONObject: result))
    }

    public struct Merge {
        public let notes: [DayNote]
        public let uploads: Set<UUID>
        public let deletions: Set<UUID>
        public let copies: [UUID: UUID]
    }

    /// Apply the plan to the full local snapshot, retaining unrelated trash and hidden notes.
    /// Only pulls and conflicts need the decrypted remote body.
    public func merging(_ snapshot: NoteBook, fetched: [UUID: DayNote], now: Date = Date()) throws -> Merge {
        var records = [UUID: DayNote]()
        for note in snapshot.notes {
            guard records.updateValue(note, forKey: note.id) == nil else { throw TeumBridge.Failure.invalidResponse }
        }
        var uploads = Set<UUID>(), deletions = Set<UUID>()
        var copies = [UUID: UUID]()
        for action in actions {
            let id = action.id
            switch action.kind {
            case .same, .absent: continue
            case .push: uploads.insert(id)
            case .delete: deletions.insert(id)
            case .trash:
                guard var note = records[id], note.isVisible else { throw TeumBridge.Failure.invalidResponse }
                note.deletedAt = now
                records[id] = note
            case .pull, .conflict:
                guard let incoming = fetched[id], incoming.id == id, incoming.isVisible else {
                    throw TeumBridge.Failure.invalidResponse
                }
                if let prior = records[id], prior.isDeleted,
                   prior.text != incoming.text || prior.audioRecordingIds != incoming.audioRecordingIds ||
                   prior.mediaAttachmentIds != incoming.mediaAttachmentIds {
                    // An edit on the other device won over deletion. Retain the old
                    // local trash item separately so it can still be recovered.
                    let retained = DayNote(
                        date: prior.date, text: prior.text, audioRecordingIds: prior.audioRecordingIds,
                        transcriptionStatus: prior.transcriptionStatus, mediaAttachmentIds: prior.mediaAttachmentIds,
                        mediaAttachments: prior.mediaAttachments, deletedAt: prior.deletedAt
                    )
                    records[retained.id] = retained
                }
                if action.kind == .conflict {
                    guard let copy = action.copy, let local = records[id], local.isVisible, copy != id else {
                        throw TeumBridge.Failure.invalidResponse
                    }
                    let duplicate = DayNote(
                        id: copy, date: local.date, text: local.text, audioRecordingIds: local.audioRecordingIds,
                        transcriptionStatus: local.transcriptionStatus, mediaAttachmentIds: local.mediaAttachmentIds,
                        mediaAttachments: local.mediaAttachments
                    )
                    // A retried commit may already contain this exact deterministic copy.
                    if let existing = records[copy] ?? fetched[copy] {
                        guard existing.text == duplicate.text,
                              existing.audioRecordingIds == duplicate.audioRecordingIds,
                              existing.mediaAttachmentIds == duplicate.mediaAttachmentIds,
                              !existing.isDeleted else { throw TeumBridge.Failure.invalidResponse }
                    } else {
                        records[copy] = duplicate
                        copies[copy] = id
                        uploads.insert(copy)
                    }
                }
                records[id] = incoming
            }
        }
        var notes = snapshot.notes.compactMap { records.removeValue(forKey: $0.id) }
        notes.append(contentsOf: records.values.sorted { $0.date > $1.date })
        return Merge(notes: notes, uploads: uploads, deletions: deletions, copies: copies)
    }
}
