import Foundation

/// Why an App Group store (`NoteStore`, `DDayStore`) could not be read or written.
///
/// Reading never pretends: stored data that cannot be decoded is an error, not an empty list, so
/// nobody saves an empty list over data that is still on disk.
public enum StoreError: Error, LocalizedError {
    /// The stored data could not be decoded. It is left untouched.
    case unreadable(String)
    case unwritable(String)

    public var errorDescription: String? {
        switch self {
        case let .unreadable(reason): "Stored data could not be read: \(reason)"
        case let .unwritable(reason): "Data could not be saved: \(reason)"
        }
    }
}
