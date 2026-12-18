import Foundation

public struct DDay: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var date: Date

    /// The marker color on the calendar and the widget; nil = no color (`.prd/01-spec.md` §3).
    public var color: HexColor?

    public init(id: UUID = UUID(), title: String, date: Date, color: HexColor? = nil) {
        self.id = id
        self.title = title
        self.date = date
        self.color = color
    }

    /// Whole days from the day of `now` to the D-Day's day on `grid`: 3 = three days to go
    /// ("D-3"), 0 = today ("D-Day"), -2 = two days ago ("D+2"). Only the two calendar days count,
    /// not the time of day of either date — the one remaining-days rule for the app and widgets.
    public func daysRemaining(from now: Date, grid: TimeGrid) -> Int {
        grid.day(of: now).days(to: grid.day(of: date))
    }

    /// "D-3", "D-Day", "D+2" for `daysRemaining` 3, 0, -2.
    public static func label(daysRemaining days: Int) -> String {
        if days > 0 { return "D-\(days)" }
        if days < 0 { return "D+\(-days)" }
        return "D-Day"
    }
}
