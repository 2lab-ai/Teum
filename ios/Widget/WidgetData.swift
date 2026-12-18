import Foundation
import TeumWidgetSupport
import TeumCore

/// What the widgets read: the app's stores in the App Group (`NoteStore`, `DDayStore`), read fresh
/// for every timeline, so a widget reloaded right after the app saved shows the new data. Widgets
/// never write; a store that cannot be read shows as empty.
enum WidgetData {
    /// Notes the app shows (`DayNote.isVisible`), storage order.
    static func notes() -> [DayNote] {
        (try? NoteStore().load())?.visible ?? []
    }

    /// The newest visible note: the quick-note widget's "last note".
    static func lastNote() -> DayNote? {
        notes().max { $0.date < $1.date }
    }

    static func ddays() -> [DDay] {
        (try? DDayStore().load()) ?? []
    }

    /// Days with a public holiday for the country picked in Settings (`HolidayService` stores them).
    static func holidays(grid: TimeGrid) -> Set<CalendarDate> {
        guard let data = UserDefaults.appGroup?.data(forKey: SharedDataKey.holidays),
              let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return [] }
        return Set(items.compactMap { item in
            (item["date"] as? TimeInterval).map { grid.day(of: Date(timeIntervalSince1970: $0)) }
        })
    }
}
