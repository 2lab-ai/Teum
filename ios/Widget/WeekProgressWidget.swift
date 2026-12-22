//
//  WeekProgressWidget.swift
//  Widget
//
//  Week Progress Widget for ADHD Time Blindness
//

import AppIntents
import TeumWidgetSupport
import TeumCore
import SwiftUI
import WidgetKit

// MARK: - Timeline Entry

struct WeekProgressEntry: TimelineEntry {
    let date: Date
    let weekNumber: Int
    let year: Int
    let progress: Double
    let daysProgress: [DayProgress]
    let notesThisWeek: Int
    let configuration: WeekProgressIntent
}

struct DayProgress {
    let dayName: String
    let dayNumber: Int
    let isComplete: Bool
    let isToday: Bool
    let progress: Double // 0.0 to 1.0 for current day
}

// MARK: - Widget Configuration Intent

struct WeekProgressIntent: AppIntent, WidgetConfigurationIntent {
    static var title = LocalizedStringResource("widget.week.configuration_title", defaultValue: "Week Progress Configuration")
    static var description = IntentDescription(LocalizedStringResource("widget.week.configuration_description", defaultValue: "Configure your week progress widget"))

    @Parameter(title: "Show Notes Count", default: true)
    var showNotesCount: Bool

    @Parameter(title: "Color Theme", default: .mono)
    var colorTheme: WeekColorTheme

    init() {}

    init(showNotesCount: Bool, colorTheme: WeekColorTheme) {
        self.showNotesCount = showNotesCount
        self.colorTheme = colorTheme
    }

    func perform() async throws -> some IntentResult {
        .result()
    }
}

enum WeekColorTheme: String, AppEnum {
    case mono
    case blue
    case purple
    case green
    case orange

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Color Theme")
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .mono: DisplayRepresentation(title: "Mono (Default)"),
        .blue: DisplayRepresentation(title: "Blue"),
        .purple: DisplayRepresentation(title: "Purple"),
        .green: DisplayRepresentation(title: "Green"),
        .orange: DisplayRepresentation(title: "Orange"),
    ]

    var gradient: LinearGradient {
        switch self {
        case .mono: LinearGradient(colors: [Color.primary.opacity(0.77), Color.primary], startPoint: .leading, endPoint: .trailing)
        case .blue: LinearGradient(colors: [.blue, Color(hex: "5856D6")], startPoint: .leading, endPoint: .trailing)
        case .purple: LinearGradient(
                colors: [Color(hex: "5856D6"), Color(hex: "BF5AF2")],
                startPoint: .leading,
                endPoint: .trailing
            )
        case .green: LinearGradient(
                colors: [Color(hex: "34C759"), Color(hex: "30D158")],
                startPoint: .leading,
                endPoint: .trailing
            )
        case .orange: LinearGradient(
                colors: [Color(hex: "FF9500"), Color(hex: "FF6B35")],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
    }
}

// MARK: - Timeline Provider

struct WeekProgressProvider: AppIntentTimelineProvider {
    func placeholder(in _: Context) -> WeekProgressEntry {
        WeekProgressEntry(
            date: Date(),
            weekNumber: 52,
            year: 2024,
            progress: 0.75,
            daysProgress: createMockDaysProgress(),
            notesThisWeek: 23,
            configuration: WeekProgressIntent()
        )
    }

    func snapshot(for configuration: WeekProgressIntent, in _: Context) async -> WeekProgressEntry {
        let data = calculateWeekProgress(for: Date(), configuration: configuration)
        return data
    }

    func timeline(for configuration: WeekProgressIntent, in _: Context) async -> Timeline<WeekProgressEntry> {
        var entries: [WeekProgressEntry] = []
        let currentDate = Date()

        // Generate entries for next 24 hours (hourly updates)
        for hourOffset in 0 ..< 24 {
            let entryDate = currentDate.addingTimeInterval(Double(hourOffset) * 3600)
            let entry = calculateWeekProgress(for: entryDate, configuration: configuration)
            entries.append(entry)
        }

        return Timeline(entries: entries, policy: .atEnd)
    }

    /// Week from the user's week start (TimeGrid), not the device's first weekday.
    private func calculateWeekProgress(for date: Date, configuration: WeekProgressIntent) -> WeekProgressEntry {
        let grid = TimeGrid.onThisDevice
        let weekNumber = grid.weekNumber(of: date)
        let week = grid.week(containing: date)

        // Calculate week progress
        let startOfWeek = grid.date(of: week[0])
        let endOfWeek = grid.date(of: grid.adding(days: 7, to: week[0]))
        let totalSeconds = endOfWeek.timeIntervalSince(startOfWeek)
        let elapsedSeconds = date.timeIntervalSince(startOfWeek)
        let progress = min(max(elapsedSeconds / totalSeconds, 0), 1)

        // Calculate days progress
        let daysProgress = calculateDaysProgress(for: date, week: week, grid: grid)

        // Get notes count from DayNoteManager
        let notesCount = getNotesCountForWeek(startOfWeek: startOfWeek, endOfWeek: endOfWeek)

        return WeekProgressEntry(
            date: date,
            weekNumber: weekNumber.week,
            year: weekNumber.year,
            progress: progress,
            daysProgress: daysProgress,
            notesThisWeek: notesCount,
            configuration: configuration
        )
    }

    private func calculateDaysProgress(for date: Date, week: [CalendarDate], grid: TimeGrid) -> [DayProgress] {
        var days: [DayProgress] = []
        let today = grid.day(of: date)

        for day in week {
            let dayDate = grid.date(of: day)
            let dayName = dayAbbreviation(for: dayDate)
            let dayNumber = day.day
            let isToday = day == today

            var dayProgress: Double = 0
            var isComplete = false

            if isToday {
                let interval = grid.dayInterval(containing: date)
                dayProgress = min(max(date.timeIntervalSince(interval.start) / interval.duration, 0), 1)
            } else if dayDate < date {
                isComplete = true
                dayProgress = 1.0
            }

            days.append(DayProgress(
                dayName: dayName,
                dayNumber: dayNumber,
                isComplete: isComplete,
                isToday: isToday,
                progress: dayProgress
            ))
        }

        return days
    }

    private func dayAbbreviation(for date: Date) -> String {
        let formatter = WidgetLocalizationHelper.createDateFormatter()
        formatter.dateFormat = "EEE"
        return String(formatter.string(from: date).prefix(1))
    }

    private func getNotesCountForWeek(startOfWeek: Date, endOfWeek: Date) -> Int {
        WidgetData.notes().filter { $0.date >= startOfWeek && $0.date < endOfWeek }.count
    }

    private func createMockDaysProgress() -> [DayProgress] {
        [
            DayProgress(dayName: "M", dayNumber: 25, isComplete: true, isToday: false, progress: 1.0),
            DayProgress(dayName: "T", dayNumber: 26, isComplete: true, isToday: false, progress: 1.0),
            DayProgress(dayName: "W", dayNumber: 27, isComplete: true, isToday: false, progress: 1.0),
            DayProgress(dayName: "T", dayNumber: 28, isComplete: false, isToday: true, progress: 0.75),
            DayProgress(dayName: "F", dayNumber: 29, isComplete: false, isToday: false, progress: 0),
            DayProgress(dayName: "S", dayNumber: 30, isComplete: false, isToday: false, progress: 0),
            DayProgress(dayName: "S", dayNumber: 31, isComplete: false, isToday: false, progress: 0),
        ]
    }
}

// MARK: - Widget Views

struct WeekProgressWidgetView: View {
    let entry: WeekProgressEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        switch family {
        case .systemSmall: SmallWeekProgressView(entry: entry)
        case .systemMedium: MediumWeekProgressView(entry: entry)
        case .systemLarge: LargeWeekProgressView(entry: entry)
        default: SmallWeekProgressView(entry: entry)
        }
    }
}

struct SmallWeekProgressView: View {
    let entry: WeekProgressEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(WidgetStrings.localizedWithNumber("widget.week.week_number", entry.weekNumber))
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Spacer()
                Text("\(Int(entry.progress * 100))%")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
            }

            // Progress bar
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.gray.opacity(0.2))

                    RoundedRectangle(cornerRadius: 4)
                        .fill(entry.configuration.colorTheme.gradient)
                        .frame(width: geometry.size.width * CGFloat(entry.progress))
                }
            }
            .frame(height: 8)

            Text(formatCurrentTime())
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundColor(.secondary)
        }
        .padding()
        .widgetURL(DeepLink.week.url)
    }

    private func formatCurrentTime() -> String {
        let formatter = WidgetLocalizationHelper.createDateFormatter()
        formatter.dateFormat = "EEE HH:mm"
        return formatter.string(from: entry.date)
    }
}

struct MediumWeekProgressView: View {
    let entry: WeekProgressEntry

    var body: some View {
        VStack(spacing: 12) {
            // Header
            HStack {
                Text(WidgetStrings.localizedWithNumber("widget.week.week_number", entry.weekNumber))
                    .font(.headline)
                Spacer()
                Text(WidgetStrings.localizedWithNumber("widget.week.progress_done", Int(entry.progress * 100)))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            // Days progress
            HStack(spacing: 4) {
                ForEach(entry.daysProgress, id: \.dayNumber) { day in
                    VStack(spacing: 4) {
                        Text(day.dayName)
                            .font(.caption2)
                            .foregroundColor(.secondary)

                        DayProgressIndicator(day: day, colorTheme: entry.configuration.colorTheme)
                            .frame(width: 40, height: 6)
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            // Footer
            HStack {
                Text(formatRemainingTime())
                    .font(.caption)
                    .foregroundColor(.secondary)

                if entry.configuration.showNotesCount {
                    Spacer()
                    Text(WidgetStrings.localizedWithNumber("widget.week.notes_count", entry.notesThisWeek))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding()
        .widgetURL(DeepLink.week.url)
    }

    private func formatRemainingTime() -> String {
        let remaining = 7 - (entry.progress * 7)
        if remaining < 1 {
            let hours = Int(remaining * 24)
            return WidgetStrings.localizedWithNumber("widget.week.hours_remaining", hours)
        } else {
            let days = Int(remaining)
            let hours = Int((remaining - Double(days)) * 24)
            return WidgetStrings.localized("widget.week.days_hours_remaining").replacingOccurrences(of: "%d", with: String(days)).replacingOccurrences(of: "%h", with: String(hours))
        }
    }
}

struct LargeWeekProgressView: View {
    let entry: WeekProgressEntry
    @State private var isPulsing = false

    var body: some View {
        VStack(spacing: 20) {
            // Header
            HStack {
                Text(WidgetStrings.localized("widget.week.week_of_year").replacingOccurrences(of: "%w", with: String(entry.weekNumber)).replacingOccurrences(of: "%y", with: String(entry.year)))
                    .font(.title2.bold())
                Spacer()
            }

            // Calendar grid
            HStack(spacing: 8) {
                ForEach(entry.daysProgress, id: \.dayNumber) { day in
                    VStack(spacing: 8) {
                        Text(day.dayName)
                            .font(.caption.bold())
                            .foregroundColor(.secondary)

                        ZStack {
                            Circle()
                                .fill(dayColor(for: day))
                                .frame(width: 36, height: 36)

                            if day.isToday {
                                Circle()
                                    .stroke(entry.configuration.colorTheme.gradient, lineWidth: 2)
                                    .frame(width: 40, height: 40)
                                    .scaleEffect(isPulsing ? 1.1 : 1.0)
                                    .opacity(isPulsing ? 0.8 : 1.0)
                            }

                            Text("\(day.dayNumber)")
                                .font(.system(size: 14, weight: .medium, design: .rounded))
                                .foregroundColor(day.isComplete || (day.isToday && entry.configuration.colorTheme == .mono)
                                    ? Color(UIColor.systemBackground) : (day.isToday ? .white : .primary))
                        }
                    }
                }
            }

            // Progress bar
            VStack(alignment: .leading, spacing: 8) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.gray.opacity(0.15))

                        RoundedRectangle(cornerRadius: 8)
                            .fill(entry.configuration.colorTheme.gradient)
                            .frame(width: geometry.size.width * CGFloat(entry.progress))
                    }
                }
                .frame(height: 12)

                Text("\(Int(entry.progress * 100))%")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
            }

            // Time info
            VStack(alignment: .leading, spacing: 4) {
                // Smaller only when the line is too wide, such as "Wednesday, September 30 at 12:59 PM".
                ViewThatFits(in: .horizontal) {
                    Text(formatFullDateTime()).font(.headline).lineLimit(1)
                    Text(formatFullDateTime()).font(.subheadline.weight(.semibold)).lineLimit(1)
                }
                Text(formatDetailedRemainingTime())
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            // Notes count
            if entry.configuration.showNotesCount {
                HStack {
                    Image(systemName: "note.text")
                        .foregroundColor(.secondary)
                    Text(WidgetStrings.localizedWithNumber("widget.week.this_weeks_notes", entry.notesThisWeek))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                }
            }

            Spacer()
        }
        .padding()
        .onAppear {
            withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
        .widgetURL(DeepLink.week.url)
    }

    private func dayColor(for day: DayProgress) -> Color {
        if day.isComplete {
            Color(UIColor.label)
        } else if day.isToday {
            switch entry.configuration.colorTheme {
            case .mono: Color.primary
            case .blue: .blue
            case .purple: Color(hex: "5856D6")
            case .green: Color(hex: "34C759")
            case .orange: Color(hex: "FF9500")
            }
        } else {
            Color.gray.opacity(0.3)
        }
    }

    private func formatFullDateTime() -> String {
        let formatter = WidgetLocalizationHelper.createDateFormatter()
        // Weekday, month, day and time in the language's own order and wording.
        formatter.setLocalizedDateFormatFromTemplate("MMMMdEEEEjmm")
        return formatter.string(from: entry.date)
    }

    private func formatDetailedRemainingTime() -> String {
        let remaining = 7 - (entry.progress * 7)
        if remaining < 1 {
            let hours = Int(remaining * 24)
            return WidgetStrings.localizedWithNumber("widget.week.hours_left_in_week", hours)
        } else {
            let days = Int(remaining)
            let hours = Int((remaining - Double(days)) * 24)
            return WidgetStrings.localized("widget.week.days_hours_left").replacingOccurrences(of: "%d", with: String(days)).replacingOccurrences(of: "%h", with: String(hours))
        }
    }
}

struct DayProgressIndicator: View {
    let day: DayProgress
    let colorTheme: WeekColorTheme

    var body: some View {
        if day.isComplete {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color(UIColor.label))
        } else if day.isToday {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.gray.opacity(0.2))

                    RoundedRectangle(cornerRadius: 3)
                        .fill(colorTheme.gradient)
                        .frame(width: geometry.size.width * CGFloat(day.progress))
                }
            }
        } else {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.gray.opacity(0.2))
        }
    }
}

// MARK: - Widget Definition

struct WeekProgressWidget: Widget {
    let kind: String = "WeekProgressWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: WeekProgressIntent.self,
            provider: WeekProgressProvider()
        ) { entry in
            WeekProgressWidgetView(entry: entry)
                .containerBackground(Color(UIColor.systemBackground), for: .widget)
        }
        .configurationDisplayName(WidgetStrings.localized("widget.week.displayname"))
        .description(WidgetStrings.localized("widget.week.description"))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Preview

#Preview(as: .systemSmall) {
    WeekProgressWidget()
} timeline: {
    WeekProgressEntry(
        date: Date(),
        weekNumber: 52,
        year: 2024,
        progress: 0.75,
        daysProgress: [
            DayProgress(dayName: "M", dayNumber: 25, isComplete: true, isToday: false, progress: 1.0),
            DayProgress(dayName: "T", dayNumber: 26, isComplete: true, isToday: false, progress: 1.0),
            DayProgress(dayName: "W", dayNumber: 27, isComplete: true, isToday: false, progress: 1.0),
            DayProgress(dayName: "T", dayNumber: 28, isComplete: false, isToday: true, progress: 0.75),
            DayProgress(dayName: "F", dayNumber: 29, isComplete: false, isToday: false, progress: 0),
            DayProgress(dayName: "S", dayNumber: 30, isComplete: false, isToday: false, progress: 0),
            DayProgress(dayName: "S", dayNumber: 31, isComplete: false, isToday: false, progress: 0),
        ],
        notesThisWeek: 23,
        configuration: WeekProgressIntent(showNotesCount: true, colorTheme: .mono)
    )
}

#Preview(as: .systemMedium) {
    WeekProgressWidget()
} timeline: {
    WeekProgressEntry(
        date: Date(),
        weekNumber: 52,
        year: 2024,
        progress: 0.75,
        daysProgress: [
            DayProgress(dayName: "M", dayNumber: 25, isComplete: true, isToday: false, progress: 1.0),
            DayProgress(dayName: "T", dayNumber: 26, isComplete: true, isToday: false, progress: 1.0),
            DayProgress(dayName: "W", dayNumber: 27, isComplete: true, isToday: false, progress: 1.0),
            DayProgress(dayName: "T", dayNumber: 28, isComplete: false, isToday: true, progress: 0.75),
            DayProgress(dayName: "F", dayNumber: 29, isComplete: false, isToday: false, progress: 0),
            DayProgress(dayName: "S", dayNumber: 30, isComplete: false, isToday: false, progress: 0),
            DayProgress(dayName: "S", dayNumber: 31, isComplete: false, isToday: false, progress: 0),
        ],
        notesThisWeek: 23,
        configuration: WeekProgressIntent(showNotesCount: true, colorTheme: .mono)
    )
}
