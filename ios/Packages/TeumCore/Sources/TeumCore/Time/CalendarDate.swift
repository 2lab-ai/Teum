import TeumNative

/// A calendar date without a time zone, `YYYY-MM-DD`.
public struct CalendarDate: Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init?(year: Int, month: Int, day: Int) {
        guard (1 ... 9999).contains(year), (1 ... 12).contains(month), day >= 1, day <= TimeGrid.daysInMonth(year: year, month: month) else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    public init?(text: String) {
        let b = Array(text.utf8)
        guard b.count == 10, b[4] == 0x2D, b[7] == 0x2D,
              let year = digits(b, 0, 4), let month = digits(b, 5, 2), let day = digits(b, 8, 2)
        else { return nil }
        self.init(year: year, month: month, day: day)
    }

    public var text: String { pad(year, 4) + "-" + pad(month, 2) + "-" + pad(day, 2) }

    var epochDay: Int32 { teum_epoch_day(Int32(year), Int32(month), Int32(day)) }

    /// Calendar days from this day to `other`, negative when `other` is earlier. Pure date
    /// arithmetic: no time zone and no daylight-saving day of 23 or 25 hours is involved.
    public func days(to other: CalendarDate) -> Int {
        Int(teum_dday(epochDay, other.epochDay))
    }

    public static func < (lhs: CalendarDate, rhs: CalendarDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

// MARK: - ASCII date components

private func digits(_ b: [UInt8], _ start: Int, _ count: Int) -> Int? {
    var value = 0
    for c in b[start ..< start + count] {
        guard (0x30 ... 0x39).contains(c) else { return nil }
        value = value * 10 + Int(c - 0x30)
    }
    return value
}

private func pad(_ n: Int, _ width: Int) -> String {
    let s = String(n)
    return String(repeating: "0", count: max(0, width - s.count)) + s
}
