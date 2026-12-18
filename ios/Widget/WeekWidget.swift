//
//  WeekWidget.swift
//  Widget
//

import TeumCore
import TeumWidgetSupport
import os.log
import SwiftUI
import WidgetKit

// MARK: - Week 위젯 Entry

struct WeekWidgetEntry: TimelineEntry {
    let date: Date
    let weekDays: [WeekDayData]
    let currentDayIndex: Int
    let weeklyNoteCount: Int
    let weeklyCharCount: Int
    let weekStartsMonday: Bool
}

struct WeekDayData {
    let date: Date
    let dayName: String
    let noteCount: Int
    let charCount: Int
    let isToday: Bool
    let isPast: Bool
}

// MARK: - Week 위젯 Provider

struct WeekWidgetProvider: TimelineProvider {
    private func getWeekStartsMonday() -> Bool {
        TimeGrid.onThisDevice.weekStart == .monday
    }

    /// The 7 days of this week (TimeGrid: user's week start, gregorian, this device's time zone).
    private func getWeekDays(from date: Date) -> [WeekDayData] {
        let grid = TimeGrid.onThisDevice
        let today = grid.day(of: date)

        // 캐시된 노트 데이터 가져오기
        let notes = WidgetData.notes()

        // 7일간의 데이터 생성
        var weekDays: [WeekDayData] = []
        let dateFormatter = DateFormatter()
        dateFormatter.locale = WidgetLocalizationHelper.appLocale

        for day in grid.week(containing: date) {
            let dayDate = grid.date(of: day)

            // 해당 날짜의 노트 필터링
            let interval = grid.dayInterval(containing: dayDate)
            let dayNotes = notes.filter { note in
                note.date >= interval.start && note.date < interval.end
            }

            let noteCount = dayNotes.count
            let charCount = dayNotes.reduce(0) { $0 + $1.charCount }

            // 요일 이름 가져오기
            let dayName = dateFormatter.shortWeekdaySymbols[grid.weekday(of: day) - 1]

            let dayData = WeekDayData(
                date: dayDate,
                dayName: String(dayName.prefix(1)), // 첫 글자만
                noteCount: noteCount,
                charCount: charCount,
                isToday: day == today,
                isPast: dayDate < date
            )

            weekDays.append(dayData)
        }

        return weekDays
    }

    func placeholder(in _: Context) -> WeekWidgetEntry {
        WidgetPerformanceProfiler.measure(operation: "WeekWidget_placeholder") {
            // Creating placeholder entry

            let sampleWeekDays = (0 ..< 7).map { dayIndex in
                WeekDayData(
                    date: Date(),
                    dayName: ["M", "T", "W", "T", "F", "S", "S"][dayIndex],
                    noteCount: dayIndex == 3 ? 2 : (dayIndex < 3 ? 1 : 0),
                    charCount: dayIndex == 3 ? 150 : (dayIndex < 3 ? 75 : 0),
                    isToday: dayIndex == 3,
                    isPast: dayIndex < 3
                )
            }

            return WeekWidgetEntry(
                date: Date(),
                weekDays: sampleWeekDays,
                currentDayIndex: 3,
                weeklyNoteCount: 5,
                weeklyCharCount: 375,
                weekStartsMonday: true
            )
        }
    }

    func getSnapshot(in _: Context, completion: @escaping (WeekWidgetEntry) -> Void) {
        WidgetPerformanceProfiler.measure(operation: "WeekWidget_getSnapshot") {
            // Creating snapshot entry

            let weekDays = getWeekDays(from: Date())
            let currentDayIndex = weekDays.firstIndex { $0.isToday } ?? 0
            let weeklyNoteCount = weekDays.reduce(0) { $0 + $1.noteCount }
            let weeklyCharCount = weekDays.reduce(0) { $0 + $1.charCount }

            let entry = WeekWidgetEntry(
                date: Date(),
                weekDays: weekDays,
                currentDayIndex: currentDayIndex,
                weeklyNoteCount: weeklyNoteCount,
                weeklyCharCount: weeklyCharCount,
                weekStartsMonday: getWeekStartsMonday()
            )

            completion(entry)
        }
    }

    func getTimeline(in _: Context, completion: @escaping (Timeline<WeekWidgetEntry>) -> Void) {
        WidgetPerformanceProfiler.measure(operation: "WeekWidget_getTimeline") {
            // Starting timeline generation

            let now = Date()
            let weekDays = getWeekDays(from: now)
            let currentDayIndex = weekDays.firstIndex { $0.isToday } ?? 0
            let weeklyNoteCount = weekDays.reduce(0) { $0 + $1.noteCount }
            let weeklyCharCount = weekDays.reduce(0) { $0 + $1.charCount }

            let entry = WeekWidgetEntry(
                date: now,
                weekDays: weekDays,
                currentDayIndex: currentDayIndex,
                weeklyNoteCount: weeklyNoteCount,
                weeklyCharCount: weeklyCharCount,
                weekStartsMonday: getWeekStartsMonday()
            )

            // 다음 업데이트는 30분 후
            let nextUpdate = Date().addingTimeInterval(1800)
            // Next update scheduled

            let timeline = Timeline(entries: [entry], policy: .after(nextUpdate))
            completion(timeline)
        }
    }
}

// MARK: - Week 위젯 View

struct WeekWidgetEntryView: View {
    let entry: WeekWidgetEntry
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.widgetRenderingMode) var renderingMode

    var body: some View {
        SafeWidgetView(widgetName: "Week") {
            actualContent
        }
        .widgetURL(DeepLink.week.url)
    }

    private func isSundayIndex(_ index: Int) -> Bool {
        // If week starts on Monday, Sunday is at index 6
        // If week starts on Sunday, Sunday is at index 0
        entry.weekStartsMonday ? (index == 6) : (index == 0)
    }

    private var actualContent: some View {
        GeometryReader { geo in
            VStack(spacing: 8) {
                // Header
                HStack {
                    Text(WidgetStrings.localized("widget.week.displayname"))
                        .font(.headline)
                    Spacer()
                    Text(WidgetStrings.localizedWithNumber("widget.week.notes_count", entry.weeklyNoteCount))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                // Week visualization
                switch family {
                case .systemSmall: smallWidgetContent(geo: geo)
                case .systemMedium: mediumWidgetContent(geo: geo)
                default: smallWidgetContent(geo: geo)
                }

                // Footer
                if family == .systemMedium {
                    HStack {
                        Text(WidgetStrings.localizedWithNumber("widget.week.characters_this_week", entry.weeklyCharCount))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                }
            }
            .padding()
        }
    }

    @ViewBuilder
    private func smallWidgetContent(geo: GeometryProxy) -> some View {
        // 7개의 점으로 주간 진행률 표시
        let spacing: CGFloat = 4
        let totalWidth = geo.size.width - 32 // padding
        let dotSize = (totalWidth - spacing * 6) / 7

        HStack(spacing: spacing) {
            ForEach(0 ..< 7, id: \.self) { index in
                let dayData = entry.weekDays[index]
                VStack(spacing: 4) {
                    Circle()
                        .fill(getDotColor(for: dayData))
                        .frame(width: dotSize, height: dotSize)
                        .overlay(
                            dayData.isToday ?
                                Circle().inset(by: -1.5)
                                .stroke(Color.primary, lineWidth: 1)
                                : nil
                        )

                    Text(dayData.dayName)
                        .font(.system(size: 10))
                        .foregroundColor(isSundayIndex(index) ? .primary : .secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func mediumWidgetContent(geo: GeometryProxy) -> some View {
        // 7개의 바 형태로 각 요일별 노트 수 표시
        let spacing: CGFloat = 8
        let totalWidth = geo.size.width - 32 // padding
        let barWidth = (totalWidth - spacing * 6) / 7
        let maxHeight: CGFloat = 60

        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(0 ..< 7, id: \.self) { index in
                let dayData = entry.weekDays[index]
                VStack(spacing: 4) {
                    // Note count bar
                    ZStack(alignment: .bottom) {
                        // Background
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.gray.opacity(0.2))
                            .frame(width: barWidth, height: maxHeight)

                        // Filled bar
                        if dayData.noteCount > 0 {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(getBarColor(for: dayData))
                                .frame(width: barWidth, height: min(CGFloat(dayData.noteCount) * 15, maxHeight))
                        }

                        // Note count label
                        if dayData.noteCount > 0 {
                            Text("\(dayData.noteCount)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Color(UIColor.systemBackground))
                                .padding(.bottom, 4)
                        }
                    }

                    // Day label
                    Text(dayData.dayName)
                        .font(.system(size: 12, weight: dayData.isToday ? .bold : .regular))
                        .foregroundColor(dayData.isToday ? .primary : (isSundayIndex(index) ? .primary : .secondary))
                }
            }
        }
    }

    private func getDotColor(for dayData: WeekDayData) -> Color {
        if renderingMode == .accented {
            if dayData.noteCount > 0 {
                return Color.primary
            } else if dayData.isPast {
                return Color.primary.opacity(0.3)
            } else {
                return Color.primary.opacity(0.1)
            }
        }

        if dayData.noteCount > 0 {
            // 노트 강도에 따른 색상
            return noteIntensityColor(charCount: dayData.charCount)
        } else if dayData.isPast {
            return Color.gray.opacity(0.3)
        } else {
            return Color.gray.opacity(0.1)
        }
    }

    private func getBarColor(for dayData: WeekDayData) -> Color {
        if renderingMode == .accented {
            return Color.primary.opacity(dayData.isToday ? 1.0 : 0.8)
        }

        if dayData.isToday {
            return Color.primary
        } else {
            return noteIntensityColor(charCount: dayData.charCount)
        }
    }

    private func noteIntensityColor(charCount: Int) -> Color {
        switch NoteIntensity(charCount: charCount) {
        case .empty: Color.primary.opacity(0.75)
        case .light: Color.primary.opacity(0.78)
        case .medium: Color.primary.opacity(0.89)
        case .dark: Color.primary
        }
    }
}

// MARK: - Week 위젯 본체

struct WeekWidget: Widget {
    let kind: String = "WeekWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WeekWidgetProvider()) { entry in
            WeekWidgetEntryView(entry: entry)
        }
        .supportedFamilies([.systemSmall, .systemMedium])
        .configurationDisplayName(WidgetStrings.localized("widget.week.displayname"))
        .description(WidgetStrings.localized("widget.week.description"))
    }
}
