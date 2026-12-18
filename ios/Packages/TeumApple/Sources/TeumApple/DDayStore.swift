import Foundation
import TeumCore

/// The one D-Day store on Apple devices: `[DDay]` JSON under `SharedDataKey.ddays` in the App
/// Group. The app writes it; widgets and the backup read it. Like `NoteStore`, stored data that
/// cannot be decoded is an error (`StoreError.unreadable`), never an empty list.
public final class DDayStore: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .appGroup ?? .standard) {
        self.defaults = defaults
    }

    /// Every stored D-Day. Empty when nothing has been stored yet.
    public func load() throws -> [DDay] {
        guard let data = defaults.data(forKey: SharedDataKey.ddays) else { return [] }
        do {
            return try JSONDecoder().decode([DDay].self, from: data)
        } catch {
            throw StoreError.unreadable(String(describing: error))
        }
    }

    public func save(_ ddays: [DDay]) throws {
        do {
            try defaults.set(JSONEncoder().encode(ddays), forKey: SharedDataKey.ddays)
        } catch {
            throw StoreError.unwritable(String(describing: error))
        }
    }
}
