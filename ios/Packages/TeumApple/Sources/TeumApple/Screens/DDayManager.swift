import Foundation
import TeumCore
import WidgetKit

#if !EXTENSION
    /// The D-Days the screens observe. Every change goes through the one store (`DDayStore`,
    /// TeumApple).
    ///
    /// When the stored D-Days cannot be read, `storageError` is set and every edit is refused, so an
    /// empty list is never saved over D-Days that are still on disk.
    public final class DDayManager: ObservableObject {
        @Published public private(set) var ddays: [DDay] = []
        /// Why the stored D-Days cannot be read or written right now; nil when they can.
        @Published public private(set) var storageError: String?
        /// Counts storage failures, so the root view can show the error again when another edit is refused.
        @Published public private(set) var storageFailures = 0
        /// The stored D-Days cannot be decoded (as opposed to a failed save).
        @Published public private(set) var storeIsUnreadable = false

        private let store: DDayStore
        private let reloadWidgets: () -> Void

        public init(store: DDayStore = DDayStore(), reloadWidgets: @escaping () -> Void = { WidgetCenter.shared.reloadAllTimelines() }) {
            self.store = store
            self.reloadWidgets = reloadWidgets
            if let stored = read() { ddays = stored }
        }

        public func add(_ dday: DDay) {
            edit { $0.append(dday) }
        }

        public func update(_ dday: DDay) {
            edit { ddays in
                guard let index = ddays.firstIndex(where: { $0.id == dday.id }) else { return }
                ddays[index] = dday
            }
        }

        public func delete(_ dday: DDay) {
            edit { $0.removeAll { $0.id == dday.id } }
        }

        /// The stored D-Days, or nil (with `storageError` set) when they cannot be read.
        private func read() -> [DDay]? {
            do {
                let stored = try store.load()
                if storageError != nil { storageError = nil }
                if storeIsUnreadable { storeIsUnreadable = false }
                return stored
            } catch {
                storeIsUnreadable = true
                fail(error)
                return nil
            }
        }

        /// Replaces stored D-Days that cannot be read with an empty list. Only on the user's explicit
        /// choice: the D-Days are not in the GitHub backup (`.prd/03-backup-contract.md` G11), so
        /// this deletes them for good.
        public func discardUnreadableDDays() {
            guard read() == nil, storeIsUnreadable else { return }
            do {
                try store.save([])
            } catch {
                fail(error)
                return
            }
            storageError = nil
            storeIsUnreadable = false
            ddays = []
            reloadWidgets()
            NotificationCenter.default.post(name: .ddayDataChanged, object: nil)
        }

        private func fail(_ error: Error) {
            storageError = error.localizedDescription
            storageFailures += 1
        }

        /// Loads, changes, saves and publishes. Nothing is saved when the store cannot be read.
        private func edit(_ change: (inout [DDay]) -> Void) {
            guard var stored = read() else { return }
            change(&stored)
            do {
                try store.save(stored)
            } catch {
                fail(error)
                return
            }
            ddays = stored
            reloadWidgets()
            NotificationCenter.default.post(name: .ddayDataChanged, object: nil)
        }
    }
#endif // !EXTENSION
