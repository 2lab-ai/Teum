//
//  WeekSlotsWidget.swift
//  Widget
//
//  A week widget rendering each day as a 4×3 grid of 12 circles
//  (1 slot = 2 hours). Provides small (2×2) and large (4×4) layouts.
//

import AppIntents
import TeumWidgetSupport
import TeumCore
import SwiftUI
import WidgetKit

// MARK: - Models

struct WeekSlotsEntry: TimelineEntry {
    let date: Date
    let weekNumber: Int
    let year: Int
    let days: [WeekSlotsDay]
    let configuration: WeekSlotsIntent
}

struct WeekSlotsDay: Identifiable, Hashable {
    enum SlotState: Hashable { case completed, current, upcoming }

    let id: Int // 0..6
    let date: Date
    let weekdayLetter: String // localized first letter
    let dayNumber: Int
    let isToday: Bool
    let notes: Int
    // Optional weather fields can be added later via App Group
    let slots: [SlotState] // 12 items
}

// MARK: - Intent

struct WeekSlotsIntent: AppIntent, WidgetConfigurationIntent {
    static var title = LocalizedStringResource("widget.week.configuration_title", defaultValue: "Week Slots Configuration")
    static var description = IntentDescription(LocalizedStringResource("widget.week.configuration_description", defaultValue: "Configure the week slots widget"))

    @Parameter(title: "Show Per-day Info", default: true)
    var showPerDayInfo: Bool

    @Parameter(title: "Color Theme", default: .mono)
    var colorTheme: WeekColorTheme

    init() {}
}

// MARK: - Provider

struct WeekSlotsProvider: AppIntentTimelineProvider {
    func placeholder(in _: Context) -> WeekSlotsEntry {
        WeekSlotsEntry(
            date: Date(),
            weekNumber: 35,
            year: 2025,
            days: Self.mockDays(date: Date()),
            configuration: WeekSlotsIntent()
        )
    }

    func snapshot(for configuration: WeekSlotsIntent, in _: Context) async -> WeekSlotsEntry {
        makeEntry(for: Date(), configuration: configuration)
    }

    func timeline(for configuration: WeekSlotsIntent, in _: Context) async -> Timeline<WeekSlotsEntry> {
        let now = Date()
        var entries: [WeekSlotsEntry] = []
        // Update hourly so the current 2h slot advances correctly
        for h in 0 ..< 24 {
            let d = now.addingTimeInterval(Double(h) * 3600)
            entries.append(makeEntry(for: d, configuration: configuration))
        }
        return Timeline(entries: entries, policy: .atEnd)
    }

    /// Week from the user's week start (TimeGrid), 12 two-hour slots per day by wall clock.
    private func makeEntry(for date: Date, configuration: WeekSlotsIntent) -> WeekSlotsEntry {
        let grid = TimeGrid.onThisDevice
        let weekNumber = grid.weekNumber(of: date)
        let days = makeDays(for: date, grid: grid)
        return WeekSlotsEntry(date: date, weekNumber: weekNumber.week, year: weekNumber.year, days: days, configuration: configuration)
    }

    private func makeDays(for date: Date, grid: TimeGrid) -> [WeekSlotsDay] {
        let week = grid.week(containing: date)
        let today = grid.day(of: date)
        let currentSlot = grid.daySlot(of: date, minutesPerSlot: 120)

        // Load note counts from App Group (optional)
        let notesByDay = loadNotesCountMap(week: week, grid: grid)

        // Localized weekday letters
        let fmt = WidgetLocalizationHelper.createDateFormatter()
        fmt.dateFormat = "EEE"

        return week.enumerated().map { i, day in
            let dayDate = grid.date(of: day)
            let letter = String(fmt.string(from: dayDate).prefix(1))
            let slots: [WeekSlotsDay.SlotState] = (0 ..< 12).map { s in
                if day < today || (day == today && s < currentSlot) { return .completed }
                if day == today && s == currentSlot { return .current }
                return .upcoming
            }
            return WeekSlotsDay(
                id: i, date: dayDate, weekdayLetter: letter, dayNumber: day.day,
                isToday: day == today, notes: notesByDay[day] ?? 0, slots: slots
            )
        }
    }

    private func loadNotesCountMap(week: [CalendarDate], grid: TimeGrid) -> [CalendarDate: Int] {
        let days = Set(week)
        var map: [CalendarDate: Int] = [:]
        for n in WidgetData.notes() {
            let day = grid.day(of: n.date)
            if days.contains(day) { map[day, default: 0] += 1 }
        }
        return map
    }

    // Mock data used for placeholder
    static func mockDays(date: Date) -> [WeekSlotsDay] {
        let grid = TimeGrid.onThisDevice
        let today = grid.day(of: date)
        let fmt = WidgetLocalizationHelper.createDateFormatter(); fmt.dateFormat = "EEE"
        return grid.week(containing: date).enumerated().map { i, day in
            let d = grid.date(of: day)
            let letter = String(fmt.string(from: d).prefix(1))
            let slots = (0 ..< 12).map { _ in WeekSlotsDay.SlotState.upcoming }
            return WeekSlotsDay(id: i, date: d, weekdayLetter: letter, dayNumber: day.day, isToday: day == today, notes: i % 3, slots: slots)
        }
    }
}

// MARK: - Views

struct WeekSlotsWidgetView: View {
    let entry: WeekSlotsEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        switch family {
        case .systemSmall: WeekSlotsSmallView(entry: entry)
        case .systemLarge: WeekSlotsLargeView(entry: entry)
        default: WeekSlotsSmallView(entry: entry)
        }
    }
}

struct WeekSlotsSmallView: View {
    let entry: WeekSlotsEntry

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(WidgetStrings.localized("widget.week.week_of_year").replacingOccurrences(of: "%w", with: String(entry.weekNumber)).replacingOccurrences(of: "%y", with: String(entry.year)))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                Spacer()
            }
            // Seven equal columns, so the week always fits; the dots take the size that leaves.
            HStack(spacing: 0) {
                ForEach(entry.days) { day in
                    VStack(spacing: 2) {
                        SlotsDayGrid(day: day, theme: entry.configuration.colorTheme, gap: 0.6, inset: 1.2, corner: 4)
                        Text(day.weekdayLetter)
                            .font(.system(size: 9, weight: day.isToday ? .bold : .regular))
                            .foregroundColor(day.isToday ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            HStack { Text(formatTodayLine()).font(.system(size: 10)).foregroundColor(.secondary); Spacer() }
        }
        .padding(.horizontal, 10)
        .widgetURL(DeepLink.week.url)
    }

    private func formatTodayLine() -> String {
        let grid = TimeGrid.onThisDevice
        if let today = entry.days.first(where: { $0.isToday }) {
            let wd = today.weekdayLetter
            let d = today.dayNumber
            // rough remaining estimate
            let endOfWeek = grid.date(of: grid.adding(days: 7 - today.id, to: grid.day(of: today.date)))
            let hrs = max(0, Int(endOfWeek.timeIntervalSince(entry.date) / 3600))
            let left = WidgetStrings.localized("widget.week.days_hours_left_short")
                .replacingOccurrences(of: "%d", with: String(hrs / 24)).replacingOccurrences(of: "%h", with: String(hrs % 24))
            return "\(wd) \(d) • \(left)"
        }
        return ""
    }
}

struct WeekSlotsLargeView: View {
    let entry: WeekSlotsEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(WidgetStrings.localized("widget.week.week_of_year").replacingOccurrences(of: "%w", with: String(entry.weekNumber)).replacingOccurrences(of: "%y", with: String(entry.year)))
                    .font(.title3.bold())
                Spacer()
            }
            .padding(.leading, 4)
            HStack(alignment: .top, spacing: 0) {
                ForEach(entry.days) { day in
                    VStack(spacing: 6) {
                        SlotsDayGrid(day: day, theme: entry.configuration.colorTheme, gap: 2, inset: 4, corner: 8)
                        Text("\(day.weekdayLetter) \(day.dayNumber)")
                            .font(.system(size: 11, weight: day.isToday ? .bold : .regular))
                            .foregroundColor(day.isToday ? .primary : .secondary)
                        if entry.configuration.showPerDayInfo {
                            Text(WidgetStrings.localizedWithNumber("widget.week.notes_count", day.notes))
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 30)
        .widgetURL(DeepLink.week.url)
    }
}

struct SlotsDayGrid: View {
    let day: WeekSlotsDay
    let theme: WeekColorTheme
    let gap: CGFloat
    let inset: CGFloat
    let corner: CGFloat

    /// Dots share the width of the day's column. The box around today is drawn behind them and
    /// takes no room of its own.
    var body: some View {
        VStack(spacing: gap) {
            ForEach(0 ..< 3, id: \.self) { r in
                HStack(spacing: gap) {
                    ForEach(0 ..< 4, id: \.self) { c in
                        let idx = r * 4 + c
                        let st = day.slots[idx]
                        Circle()
                            .fill(fill(for: st))
                            .overlay(Circle().stroke(border(for: st), lineWidth: st == .current ? gap : 0))
                            .aspectRatio(1, contentMode: .fit)
                    }
                }
            }
        }
        .padding(.horizontal, inset)
        .padding(.vertical, inset + corner / 2)
        .background {
            if day.isToday {
                RoundedRectangle(cornerRadius: corner)
                    .fill(Color.primary.opacity(0.05))
                    .overlay(RoundedRectangle(cornerRadius: corner).stroke(Color.primary.opacity(0.4), lineWidth: 1))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func fill(for state: WeekSlotsDay.SlotState) -> AnyShapeStyle {
        switch state {
        case .completed:
            return AnyShapeStyle(theme.gradient)
        case .current:
            let grad = LinearGradient(colors: [colorForTheme().opacity(0.9), colorForTheme()], startPoint: .leading, endPoint: .trailing)
            return AnyShapeStyle(grad)
        case .upcoming:
            return AnyShapeStyle(Color.secondary.opacity(0.18))
        }
    }

    private func border(for state: WeekSlotsDay.SlotState) -> Color {
        state == .current ? colorForTheme() : .clear
    }

    private func colorForTheme() -> Color {
        switch theme {
        case .mono: .primary
        case .blue: .blue
        case .purple: Color(hex: "5856D6")
        case .green: Color(hex: "34C759")
        case .orange: Color(hex: "FF9500")
        }
    }
}

// MARK: - Widget

struct WeekSlotsWidget: Widget {
    let kind: String = "WeekSlotsWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: WeekSlotsIntent.self, provider: WeekSlotsProvider()) { entry in
            WeekSlotsWidgetView(entry: entry)
                .containerBackground(Color(UIColor.systemBackground), for: .widget)
        }
        .configurationDisplayName(WidgetStrings.localized("widget.weekslots.displayname"))
        .description(WidgetStrings.localized("widget.weekslots.description"))
        .supportedFamilies([.systemSmall, .systemLarge])
        // Seven days need the width; the views keep their own distance from the edge.
        .contentMarginsDisabled()
    }
}

// MARK: - Previews

#Preview(as: .systemSmall) {
    WeekSlotsWidget()
} timeline: {
    WeekSlotsEntry(date: Date(), weekNumber: 35, year: 2025, days: WeekSlotsProvider.mockDays(date: Date()), configuration: WeekSlotsIntent())
}

#Preview(as: .systemLarge) {
    WeekSlotsWidget()
} timeline: {
    WeekSlotsEntry(date: Date(), weekNumber: 35, year: 2025, days: WeekSlotsProvider.mockDays(date: Date()), configuration: WeekSlotsIntent())
}
