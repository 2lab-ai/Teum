import Foundation
import TeumCore

public extension TimeGrid {
    /// The grid for this device: its time zone and the user's week start from the App Group.
    /// Every screen and widget that draws days, weeks or years gets its grid here.
    static var onThisDevice: TimeGrid {
        TimeGrid(timeZone: .current, weekStart: SharedSettings.weekStartsMonday ? .monday : .sunday)
    }
}
