import Foundation
@testable import TeumCore
import Testing

/// D-Day: one remaining-days rule and a portable color.
@Suite("D-Day")
struct DDayTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul")!
    static let newYork = TimeZone(identifier: "America/New_York")!
    static let saoPaulo = TimeZone(identifier: "America/Sao_Paulo")!

    static func at(_ text: String, _ zone: TimeZone) -> Date {
        TimeGridTests.at(text, zone)
    }

    // MARK: Remaining days

    @Test("Calendar days count, not hours: 23:59 → 00:01 the next day is one day")
    func wholeCalendarDays() {
        let grid = TimeGrid(timeZone: Self.seoul, weekStart: .sunday)
        let dday = DDay(title: "Trip", date: Self.at("2026-03-02 00:01", Self.seoul))
        #expect(dday.daysRemaining(from: Self.at("2026-03-01 23:59", Self.seoul), grid: grid) == 1)
        #expect(dday.daysRemaining(from: Self.at("2026-03-02 23:59", Self.seoul), grid: grid) == 0)
        #expect(dday.daysRemaining(from: Self.at("2026-03-04 08:00", Self.seoul), grid: grid) == -2)
        // A D-Day saved in the evening is still 7 days away the morning a week before.
        let evening = DDay(title: "Exam", date: Self.at("2026-03-08 21:00", Self.seoul))
        #expect(evening.daysRemaining(from: Self.at("2026-03-01 09:00", Self.seoul), grid: grid) == 7)
    }

    @Test("Daylight-saving days of 23 or 25 hours count as one day")
    func daylightSaving() {
        let grid = TimeGrid(timeZone: Self.newYork, weekStart: .sunday)
        let dday = DDay(title: "Spring", date: Self.at("2026-03-09 00:30", Self.newYork))
        #expect(dday.daysRemaining(from: Self.at("2026-03-07 23:30", Self.newYork), grid: grid) == 2)
        let fall = DDay(title: "Fall", date: Self.at("2026-11-02 00:00", Self.newYork))
        #expect(fall.daysRemaining(from: Self.at("2026-10-31 23:59", Self.newYork), grid: grid) == 2)
    }

    @Test("A day that starts at 01:00 (São Paulo 2018-11-04 had no midnight) is still one day")
    func dayWithoutMidnight() {
        let grid = TimeGrid(timeZone: Self.saoPaulo, weekStart: .sunday)
        let dday = DDay(title: "No midnight", date: Self.at("2018-11-05 10:00", Self.saoPaulo))
        #expect(dday.daysRemaining(from: Self.at("2018-11-04 12:00", Self.saoPaulo), grid: grid) == 1)
        #expect(dday.daysRemaining(from: Self.at("2018-11-03 12:00", Self.saoPaulo), grid: grid) == 2)
    }

    @Test("The days are the user's: the same instant is a different day in another zone")
    func timeZoneDecidesTheDay() {
        let instant = Self.at("2026-03-01 23:00", Self.newYork) // 2026-03-02 13:00 in Seoul
        let dday = DDay(title: "Call", date: instant)
        let now = Self.at("2026-03-01 20:00", Self.newYork) // 2026-03-02 10:00 in Seoul
        #expect(dday.daysRemaining(from: now, grid: TimeGrid(timeZone: Self.newYork, weekStart: .sunday)) == 0)
        #expect(dday.daysRemaining(from: now, grid: TimeGrid(timeZone: Self.seoul, weekStart: .sunday)) == 0)
        let nextMorning = Self.at("2026-03-02 08:00", Self.newYork) // 22:00 in Seoul, same Seoul day
        #expect(dday.daysRemaining(from: nextMorning, grid: TimeGrid(timeZone: Self.newYork, weekStart: .sunday)) == -1)
        #expect(dday.daysRemaining(from: nextMorning, grid: TimeGrid(timeZone: Self.seoul, weekStart: .sunday)) == 0)
    }

    @Test func label() {
        #expect(DDay.label(daysRemaining: 3) == "D-3")
        #expect(DDay.label(daysRemaining: 0) == "D-Day")
        #expect(DDay.label(daysRemaining: -2) == "D+2")
    }

    @Test("Calendar date arithmetic across months, leap days and years")
    func calendarDateDays() {
        let d = { CalendarDate(year: $0, month: $1, day: $2)! }
        #expect(d(2026, 2, 28).days(to: d(2026, 3, 1)) == 1)
        #expect(d(2028, 2, 28).days(to: d(2028, 3, 1)) == 2)
        #expect(d(2026, 1, 1).days(to: d(2027, 1, 1)) == 365)
        #expect(d(2028, 1, 1).days(to: d(2029, 1, 1)) == 366)
        #expect(d(2026, 3, 1).days(to: d(2026, 2, 1)) == -28)
        #expect(d(1, 1, 1).days(to: d(9999, 12, 31)) == 3_652_058)
    }

    // MARK: Color and storage

    @Test("Color is stored as #RRGGBB; JSON round trip keeps every field")
    func codableRoundTrip() throws {
        let dday = DDay(title: "Launch", date: Date(timeIntervalSince1970: 1_800_000_000), color: HexColor("#ff3b30"))
        let data = try JSONEncoder().encode(dday)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("\"color\":\"#FF3B30\""))
        #expect(try JSONDecoder().decode(DDay.self, from: data) == dday)
    }

    @Test("A D-Day without a color key has no color; an invalid color is rejected")
    func decodeColor() throws {
        let id = UUID().uuidString
        let plain = #"{"id":"\#(id)","title":"T","date":0}"#
        #expect(try JSONDecoder().decode(DDay.self, from: Data(plain.utf8)).color == nil)
        let bad = #"{"id":"\#(id)","title":"T","date":0,"color":"red"}"#
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(DDay.self, from: Data(bad.utf8)) }
    }

    @Test func hexColor() {
        #expect(HexColor("#a1b2c3")?.text == "#A1B2C3")
        #expect(HexColor("A1B2C3") == nil)
        #expect(HexColor("#A1B2C") == nil)
        #expect(HexColor("#GGGGGG") == nil)
        #expect(HexColor(red: 1, green: 0.5, blue: 0).text == "#FF8000")
        #expect(HexColor(red: 2, green: -1, blue: .nan).text == "#FF0000")
        let c = HexColor("#FF8000")!
        #expect(c.red == 1 && c.blue == 0)
        #expect(HexColor(red: c.red, green: c.green, blue: c.blue) == c)
    }
}
