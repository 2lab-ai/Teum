import TeumCore
import EventKit
import Foundation
import WidgetKit

/// Public holidays for the picked country: a built-in list, plus the holiday calendars on the device
/// when the user has allowed calendar access. Written to the App Group for the year widget.
///
/// Calendar access is asked for only when the user picks a country in Settings, never at launch
/// (`.prd/01-spec.md` §3 "실행 시 권한 요청").
@available(iOS 13.0, macOS 10.15, *)
public class HolidayService: ObservableObject {
    @Published public private(set) var selectedCountry: String
    @Published private var holidays: [Date: String] = [:]

    private let eventStore = EKEventStore()
    private let userDefaults: UserDefaults
    private let selectedCountryKey = "selectedHolidayCountry"

    public init(
        userDefaults: UserDefaults = UserDefaults.appGroup ?? UserDefaults.standard
    ) {
        self.userDefaults = userDefaults
        if #available(macOS 13.0, iOS 16.0, *) {
            self.selectedCountry = userDefaults.string(forKey: selectedCountryKey) ??
                Locale.current.region?.identifier ?? "US"
        } else {
            selectedCountry = userDefaults.string(forKey: selectedCountryKey) ?? Locale.current.regionCode ?? "US"
        }
        loadHolidays(askForCalendarAccess: false)
    }

    // MARK: - Countries and holidays

    public var availableCountries: [(code: String, name: String)] {
        [
            ("US", "United States"),
            ("KR", "South Korea"),
            ("JP", "Japan"),
            ("CN", "China"),
            ("GB", "United Kingdom"),
            ("DE", "Germany"),
            ("FR", "France"),
            ("CA", "Canada"),
            ("AU", "Australia"),
            ("BR", "Brazil"),
        ]
    }

    public func getHolidays() -> [Holiday] {
        holidays.map { Holiday(date: $0.key, name: $0.value) }
    }

    public func selectCountry(_ countryCode: String) {
        selectedCountry = countryCode
        userDefaults.set(countryCode, forKey: selectedCountryKey)
        loadHolidays(askForCalendarAccess: true)
    }

    public func isHoliday(_ date: Date) -> Bool {
        let dateOnly = Calendar.current.startOfDay(for: date)
        return holidays[dateOnly] != nil
    }

    public func holidayName(for date: Date) -> String? {
        let dateOnly = Calendar.current.startOfDay(for: date)
        return holidays[dateOnly]
    }

    // MARK: - Private Methods

    /// The built-in list now, then the device's holiday calendars on top when access is (or, with
    /// `askForCalendarAccess`, becomes) allowed.
    private func loadHolidays(askForCalendarAccess: Bool) {
        holidays.removeAll()
        loadHardcodedHolidays()
        saveHolidaysToUserDefaults()
        loadSystemHolidays(askForCalendarAccess: askForCalendarAccess)
    }

    private func loadSystemHolidays(askForCalendarAccess: Bool) {
        #if os(iOS)
            let status = EKEventStore.authorizationStatus(for: .event)
            let allowed: Bool
            if #available(iOS 17.0, *) {
                allowed = status == .fullAccess
            } else {
                allowed = status == .authorized
            }
            if allowed {
                fetchHolidaysFromCalendar()
                return
            }
            guard askForCalendarAccess, status == .notDetermined else { return }
            let fetch: (Bool, Error?) -> Void = { [weak self] granted, error in
                guard granted, error == nil else { return }
                DispatchQueue.main.async { self?.fetchHolidaysFromCalendar() }
            }
            if #available(iOS 17.0, *) {
                eventStore.requestFullAccessToEvents(completion: fetch)
            } else {
                eventStore.requestAccess(to: .event, completion: fetch)
            }
        #endif
    }

    private func fetchHolidaysFromCalendar() {
        let calendars = eventStore.calendars(for: .event)
        // A subscribed team or family calendar can contain private event titles.
        // Only read calendars named for holidays in the supported countries.
        let names = ["holiday", "공휴일", "휴일", "祝日", "节假日", "節假日", "Feiertag", "jours fériés", "feriado"]
        let holidayCalendars = calendars.filter { calendar in
            names.contains { calendar.title.localizedCaseInsensitiveContains($0) }
        }

        guard !holidayCalendars.isEmpty else { return }

        let calendar = Calendar.current
        let year = calendar.component(.year, from: Date())
        let startDate = calendar.date(from: DateComponents(year: year, month: 1, day: 1))!
        let endDate = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1))!

        let predicate = eventStore.predicateForEvents(withStart: startDate, end: endDate, calendars: holidayCalendars)
        let events = eventStore.events(matching: predicate)

        for event in events {
            if let startDate = event.startDate,
               event.isAllDay,
               let title = event.title
            {
                let dateOnly = calendar.startOfDay(for: startDate)
                holidays[dateOnly] = title
            }
        }

        saveHolidaysToUserDefaults()
    }

    private func loadHardcodedHolidays() {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: Date())

        switch selectedCountry {
        case "US":
            loadUSHolidays(year: year)
        case "KR":
            loadKoreanHolidays(year: year)
        case "JP":
            loadJapaneseHolidays(year: year)
        default: loadCommonHolidays(year: year)
        }
    }

    private func loadUSHolidays(year: Int) {
        let calendar = Calendar.current

        addHoliday(calendar.date(from: DateComponents(year: year, month: 1, day: 1))!, "New Year's Day")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 7, day: 4))!, "Independence Day")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 12, day: 25))!, "Christmas Day")

        if let mlkDay = getNthWeekday(3, weekday: 2, month: 1, year: year) {
            addHoliday(mlkDay, "Martin Luther King Jr. Day")
        }

        if let memorialDay = getLastWeekday(weekday: 2, month: 5, year: year) {
            addHoliday(memorialDay, "Memorial Day")
        }

        if let laborDay = getNthWeekday(1, weekday: 2, month: 9, year: year) {
            addHoliday(laborDay, "Labor Day")
        }

        if let thanksgiving = getNthWeekday(4, weekday: 5, month: 11, year: year) {
            addHoliday(thanksgiving, "Thanksgiving Day")
        }
    }

    private func loadKoreanHolidays(year: Int) {
        let calendar = Calendar.current

        addHoliday(calendar.date(from: DateComponents(year: year, month: 1, day: 1))!, "신정")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 3, day: 1))!, "삼일절")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 5, day: 5))!, "어린이날")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 6, day: 6))!, "현충일")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 8, day: 15))!, "광복절")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 10, day: 3))!, "개천절")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 10, day: 9))!, "한글날")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 12, day: 25))!, "크리스마스")
    }

    private func loadJapaneseHolidays(year: Int) {
        let calendar = Calendar.current

        addHoliday(calendar.date(from: DateComponents(year: year, month: 1, day: 1))!, "元日")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 2, day: 11))!, "建国記念の日")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 2, day: 23))!, "天皇誕生日")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 4, day: 29))!, "昭和の日")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 5, day: 3))!, "憲法記念日")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 5, day: 4))!, "みどりの日")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 5, day: 5))!, "こどもの日")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 8, day: 11))!, "山の日")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 11, day: 3))!, "文化の日")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 11, day: 23))!, "勤労感謝の日")

        if let comingOfAge = getNthWeekday(2, weekday: 2, month: 1, year: year) {
            addHoliday(comingOfAge, "成人の日")
        }

        if let marineDay = getNthWeekday(3, weekday: 2, month: 7, year: year) {
            addHoliday(marineDay, "海の日")
        }

        if let respectAged = getNthWeekday(3, weekday: 2, month: 9, year: year) {
            addHoliday(respectAged, "敬老の日")
        }

        if let sportsDay = getNthWeekday(2, weekday: 2, month: 10, year: year) {
            addHoliday(sportsDay, "スポーツの日")
        }
    }

    private func loadCommonHolidays(year: Int) {
        let calendar = Calendar.current

        addHoliday(calendar.date(from: DateComponents(year: year, month: 1, day: 1))!, "New Year's Day")
        addHoliday(calendar.date(from: DateComponents(year: year, month: 12, day: 25))!, "Christmas Day")
    }

    private func addHoliday(_ date: Date, _ name: String) {
        holidays[Calendar.current.startOfDay(for: date)] = name
    }

    private func saveHolidaysToUserDefaults() {
        let holidayArray = holidays.map { date, name in
            ["date": date.timeIntervalSince1970, "name": name]
        }

        if let data = try? JSONSerialization.data(withJSONObject: holidayArray, options: []) {
            userDefaults.set(data, forKey: SharedDataKey.holidays)
            userDefaults.set(selectedCountry, forKey: "holidayCountry")

            #if os(iOS)
                if #available(iOS 14.0, *) {
                    WidgetCenter.shared.reloadAllTimelines()
                }
            #endif
        }
    }

    private func getNthWeekday(_ nthOccurrence: Int, weekday: Int, month: Int, year: Int) -> Date? {
        let calendar = Calendar.current
        var components = DateComponents()
        components.year = year
        components.month = month
        components.weekday = weekday
        components.weekdayOrdinal = nthOccurrence
        return calendar.date(from: components)
    }

    private func getLastWeekday(weekday: Int, month: Int, year: Int) -> Date? {
        let calendar = Calendar.current

        guard let firstOfNextMonth = calendar.date(from: DateComponents(year: year, month: month + 1, day: 1)),
              let lastOfMonth = calendar.date(byAdding: .day, value: -1, to: firstOfNextMonth)
        else {
            return nil
        }

        let lastWeekday = calendar.component(.weekday, from: lastOfMonth)
        let daysToSubtract = (lastWeekday - weekday + 7) % 7
        return calendar.date(byAdding: .day, value: -daysToSubtract, to: lastOfMonth)
    }
}
