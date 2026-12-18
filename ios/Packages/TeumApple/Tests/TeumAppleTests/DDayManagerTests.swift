import Foundation
import TeumApple
import TeumCore
import Testing

@Suite("DDayManager: edits go through DDayStore; an unreadable store is never overwritten")
struct DDayManagerTests {
    private func makeStore() -> (DDayStore, UserDefaults) {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        return (DDayStore(defaults: defaults), defaults)
    }

    @Test("add, update and delete are saved")
    func edits() throws {
        let (store, _) = makeStore()
        var reloads = 0
        let manager = DDayManager(store: store, reloadWidgets: { reloads += 1 })
        let trip = DDay(title: "Trip", date: Date(timeIntervalSince1970: 1_800_000_000))
        let exam = DDay(title: "Exam", date: Date(timeIntervalSince1970: 1_810_000_000))

        manager.add(trip)
        manager.add(exam)
        var renamed = trip
        renamed.title = "Holiday"
        manager.update(renamed)
        manager.delete(exam)

        #expect(manager.ddays == [renamed])
        #expect(try store.load() == [renamed])
        #expect(reloads == 4)
        // A second manager reads what the first saved.
        #expect(DDayManager(store: store, reloadWidgets: {}).ddays == [renamed])
    }

    @Test("unreadable store: storageError is set, edits are refused, the stored bytes stay")
    func unreadableStore() throws {
        let (store, defaults) = makeStore()
        let garbage = Data("not json".utf8)
        defaults.set(garbage, forKey: SharedDataKey.ddays)

        let manager = DDayManager(store: store, reloadWidgets: {})
        #expect(manager.storageError != nil)
        #expect(manager.ddays.isEmpty)

        #expect(manager.storeIsUnreadable)
        let failures = manager.storageFailures

        manager.add(DDay(title: "Trip", date: Date()))
        #expect(manager.ddays.isEmpty)
        #expect(manager.storageFailures > failures) // the refused edit shows the error again
        #expect(defaults.data(forKey: SharedDataKey.ddays) == garbage)
        #expect(throws: StoreError.self) { try store.load() }

        // Only the user's explicit choice replaces the unreadable data.
        manager.discardUnreadableDDays()
        #expect(manager.storageError == nil)
        #expect(!manager.storeIsUnreadable)
        #expect(try store.load().isEmpty)
        manager.add(DDay(title: "Trip", date: Date()))
        #expect(manager.ddays.count == 1)
    }

    @Test("discarding does nothing while the store is readable")
    func discardKeepsReadableData() throws {
        let (store, _) = makeStore()
        let manager = DDayManager(store: store, reloadWidgets: {})
        manager.add(DDay(title: "Trip", date: Date()))
        manager.discardUnreadableDDays()
        #expect(try store.load().count == 1)
    }
}
