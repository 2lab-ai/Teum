import Foundation

/// A restore may replace local notes only when each discovered file supplies exactly
/// one matching note. The separately downloaded media has its own completion state.
public struct RestoreBatch {
    public enum Failure: Error { case malformedFile, duplicate, incomplete, localChanges }

    private var notes: [DayNote] = []
    private var seen: Set<UUID> = []
    private let expected: Int

    public init(fileCount: Int) { expected = fileCount }

    public mutating func append(_ payload: [DayNote], from path: String) throws {
        let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        guard payload.count == 1, let note = payload.first, UUID(uuidString: name) == note.id else {
            throw Failure.malformedFile
        }
        guard seen.insert(note.id).inserted else { throw Failure.duplicate }
        notes.append(note)
    }

    public func validated() throws -> [DayNote] {
        guard expected > 0, notes.count == expected else { throw Failure.incomplete }
        return notes
    }
}
