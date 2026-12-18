import Foundation

public extension Notification.Name {
    /// Posted after the stored notes change (`NoteStore` via `DayNoteManager`).
    static let dayNoteDataChanged = Notification.Name("dayNoteDataChanged")
    /// Posted after the stored D-Days change.
    static let ddayDataChanged = Notification.Name("ddayDataChanged")
}

/// Reloads widget timelines after stored data changed; `WidgetCenter` in the app, a stub in tests.
public protocol WidgetReloader {
    func reloadAllTimelines()
}
