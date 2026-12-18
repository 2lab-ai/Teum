//
//  YearWidget.swift
//  Widget
//

import TeumCore
import TeumApple
import os.log
import SwiftUI
import WidgetKit

// MARK: - Year 위젯 Entry

struct YearWidgetEntry: TimelineEntry {
    let date: Date
    let columns: Int
    let totalDots: Int
    let meaningfulDots: Int
    let filledDots: Int
    var days = YearDays()
}

/// What the year grid draws on each day, read once per entry from the stores (`WidgetData`) —
/// not once per dot.
struct YearDays {
    /// Days with at least one visible note: the green ring.
    var withNotes: Set<CalendarDate> = []
    /// The D-Day on each day; when several fall on one day, the last stored one.
    var ddays: [CalendarDate: DDay] = [:]
    var holidays: Set<CalendarDate> = []

    init() {}

    init(grid: TimeGrid) {
        withNotes = Set(WidgetData.notes().map { grid.day(of: $0.date) })
        for dday in WidgetData.ddays() {
            ddays[grid.day(of: dday.date)] = dday
        }
        holidays = WidgetData.holidays(grid: grid)
    }
}

// MARK: - Year 위젯 Provider

struct YearWidgetProvider: TimelineProvider {
    /// Large widget only: 21 × 18 cells, one dot per day of the year — 365, or 366 in a leap year.
    private func layoutForFamily(_: WidgetFamily, year: Int)
        -> (columns: Int, rows: Int, totalDots: Int, meaningfulDots: Int)
    {
        let days = TimeGrid.daysInYear(year)
        return (21, 18, days, days)
    }

    /// The real entry for `date`: filled dots = days of the year already over (TimeGrid).
    private func entry(at date: Date, family: WidgetFamily) -> YearWidgetEntry {
        let grid = TimeGrid.onThisDevice
        let progress = grid.yearProgress(at: date)
        let (columns, _, totalDots, meaningfulDots) = layoutForFamily(family, year: progress.year)
        return YearWidgetEntry(
            date: date, columns: columns, totalDots: totalDots,
            meaningfulDots: meaningfulDots, filledDots: progress.elapsedDays,
            days: YearDays(grid: grid)
        )
    }

    func placeholder(in context: Context) -> YearWidgetEntry {
        WidgetPerformanceProfiler.measure(operation: "YearWidget_placeholder") {
            // Logger output for debugging - removed for production
            WidgetPerformanceProfiler.logMemoryUsage(stage: "placeholder_start")

            let (columns, _, totalDots, meaningfulDots) = layoutForFamily(context.family, year: TimeGrid.onThisDevice.day(of: Date()).year)
            // 안전한 기본값 제공
            let entry = YearWidgetEntry(
                date: Date(),
                columns: columns,
                totalDots: totalDots,
                meaningfulDots: max(1, meaningfulDots),
                filledDots: max(0, meaningfulDots / 2)
            )

            WidgetPerformanceProfiler.logMemoryUsage(stage: "placeholder_end")
            return entry
        }
    }

    func getSnapshot(in context: Context, completion: @escaping (YearWidgetEntry) -> Void) {
        WidgetPerformanceProfiler.measure(operation: "YearWidget_getSnapshot") {
            // Logger output for debugging - removed for production
            WidgetPerformanceProfiler.logMemoryUsage(stage: "snapshot_start")

            let entry = entry(at: Date(), family: context.family)

            WidgetPerformanceProfiler.logMemoryUsage(stage: "snapshot_end")
            completion(entry)
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<YearWidgetEntry>) -> Void) {
        WidgetPerformanceProfiler.measure(operation: "YearWidget_getTimeline") {
            // Logger output for debugging - removed for production
            WidgetPerformanceProfiler.logMemoryUsage(stage: "timeline_start")

            let now = Date()
            let entry = entry(at: now, family: context.family)

            WidgetPerformanceProfiler.logMemoryUsage(stage: "timeline_calculations_done")

            // 다음 자정에 다시 그린다
            let nextUpdate = TimeGrid.onThisDevice.dayInterval(containing: now).end

            // Logger output for debugging - removed for production
            let timeline = Timeline(entries: [entry], policy: .after(nextUpdate))

            WidgetPerformanceProfiler.logMemoryUsage(stage: "timeline_end")
            // Logger output for debugging - removed for production
            completion(timeline)
        }
    }
}

// MARK: - Year 위젯 View

struct YearWidgetEntryView: View {
    let entry: YearWidgetEntry

    var body: some View {
        SafeWidgetView(widgetName: "Year") {
            actualContent
        }
    }

    private var actualContent: some View {
        GeometryReader { geo in
            let padding: CGFloat = 12
            let spacing: CGFloat = 6
            let availableWidth = geo.size.width - 2 * padding - spacing * CGFloat(entry.columns - 1)
            let dotSize = availableWidth / CGFloat(entry.columns)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(WidgetStrings.localizedWithNumber("widget.year.title", TimeGrid.onThisDevice.day(of: entry.date).year))
                        .font(.headline)
                    Spacer()
                    let progress = entry.meaningfulDots > 0
                        ? Int(Double(entry.filledDots) / Double(entry.meaningfulDots) * 100)
                        : 0
                    Text("\(progress)%")
                        .font(.caption)
                }

                HStack(alignment: .top, spacing: 4) {
                    // Month indicators column
                    if showMonthIndicatorsFromSettings() {
                        VStack(spacing: spacing) {
                            ForEach(0 ..< 18, id: \.self) { rowIndex in
                                let month = getMonthForRow(rowIndex, columns: entry.columns)
                                Text(month > 0 ? "\(month)" : "")
                                    .font(.system(size: 8, weight: .light))
                                    .foregroundColor(subtleTextColor)
                                    .frame(width: 12, height: dotSize)
                            }
                        }
                    }

                    // Year calendar grid
                    ZStack(alignment: .topLeading) {
                        LazyVGrid(
                            columns: Array(
                                repeating: GridItem(.fixed(dotSize), spacing: spacing),
                                count: entry.columns
                            ),
                            spacing: spacing
                        ) {
                            ForEach(0 ..< entry.totalDots, id: \.self) { index in
                                if index < entry.meaningfulDots {
                                    // Only daily view for Large widget
                                    dayDot(
                                        index: index,
                                        filledCount: entry.filledDots,
                                        dotSize: dotSize
                                    )
                                } else {
                                    Circle()
                                        .frame(width: dotSize, height: dotSize)
                                        .foregroundColor(.clear)
                                }
                            }
                        }

                        // Overlay weekend separators
                        if entry.columns >= 21, showWeekendSeparatorsFromSettings() {
                            weekendSeparatorOverlay(spacing: spacing, dotSize: dotSize)
                        }
                    }
                }
                .frame(maxHeight: .infinity)

                // Today's note status message - simplified
                if showTodayNoteStatus() {
                    if !entry.days.withNotes.contains(TimeGrid.onThisDevice.day(of: Date())) {
                        Text(WidgetStrings.localized("widget.year.record_today", comment: "Record today prompt"))
                            .font(.system(size: 9, weight: .light))
                            .foregroundColor(subtleTextColor)
                            .padding(.top, 4)
                    }
                }
            }
            .padding(padding)
        }
    }

    @ViewBuilder
    private func dayDot(index: Int, filledCount: Int, dotSize: CGFloat) -> some View {
        let grid = TimeGrid.onThisDevice
        let thisDay = grid.adding(days: index, to: CalendarDate(year: grid.day(of: entry.date).year, month: 1, day: 1)!)

        let isToday = thisDay == grid.day(of: Date())
        let weekday = grid.weekday(of: thisDay)
        let isSunday = (weekday == 1)
        let isSaturday = (weekday == 7)

        let isHoliday = entry.days.holidays.contains(thisDay)

        // In tinted mode, suppress D-Day per design; use only when not accented
        let ddayColor = renderingMode == .accented ? nil : entry.days.ddays[thisDay]?.color.map(Color.init)
        let baseColor = ddayColor ?? getCircleColor(
            isFilled: index < filledCount,
            isSunday: isSunday,
            isSaturday: isSaturday,
            isHoliday: isHoliday
        )
        // Bold green ring for notes
        let hasNote = entry.days.withNotes.contains(thisDay)
        let ringColor = hasNote ? Color.green : .clear

        // Simplified: Only show dot with D-Day color and bold green ring for notes
        // Draw fill first, then stroke so ring is visible
        ZStack {
            Circle()
                .fill(baseColor)
            if ringColor != .clear {
                Circle().stroke(ringColor, lineWidth: 2)
            }
        }
        .frame(width: dotSize, height: dotSize)
        .overlay {
            // Optional: Today triangle
            if isToday, showTodayTriangleFromSettings() {
                TriangleShape()
                    .fill(Color.primary)
                    .frame(width: dotSize * 0.45, height: dotSize * 0.35)
                    .offset(y: -dotSize * 0.75)
            }

            // Optional: First day labels
            if showFirstDayLabelsFromSettings(), thisDay.day == 1 {
                Text("1")
                    .font(.system(size: dotSize * 0.4, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: dotSize * 0.6, height: dotSize * 0.6)
                    .background(Circle().fill(Color.red.opacity(0.8)))
                    .offset(x: dotSize * 0.35, y: -dotSize * 0.35)
            }
        }
    }

    // Removed memory check as it's not in TO-BE spec

    @Environment(\.colorScheme) var colorScheme
    @Environment(\.widgetRenderingMode) var renderingMode

    private var disabledColor: Color {
        if colorScheme == .light {
            return .gray.opacity(0.2)
        }
        return .gray.opacity(0.3)
    }

    private var subtleTextColor: Color {
        if colorScheme == .light {
            return .gray.opacity(0.6)
        }
        return .gray.opacity(0.4)
    }

    private func getCircleColor(isFilled: Bool, isSunday: Bool, isSaturday: Bool, isHoliday: Bool = false) -> Color {
        // In tinted mode, use primary color variations
        if renderingMode == .accented {
            if isFilled {
                return Color.primary
            } else {
                return Color.primary.opacity(0.2)
            }
        }

        if isFilled {
            if isSunday || isHoliday {
                return Color.primary.opacity(0.8)
            } else if isSaturday {
                return Color.primary.opacity(0.9)
            }
            return Color.primary
        }

        let (sundayColor, saturdayColor) = getSundaySaturdayColors()

        // Holidays get same color as Sunday
        if isSunday || isHoliday, let sColor = sundayColor {
            return sColor
        } else if isSaturday, let satColor = saturdayColor {
            return satColor
        }
        return disabledColor
    }

    private func getSundaySaturdayColors() -> (Color?, Color?) {
        // "custom" has no stored colour (the app never wrote one); colorFromChoice gives its fallback.
        let sundayColor: Color? = colorFromChoice(SharedSettings.sundayColorChoice, customColor: nil)
        return (sundayColor, sundayColor?.opacity(0.5))
    }

    private func colorFromChoice(_ choice: String, customColor: Color?) -> Color? {
        switch choice {
        case "none":
            nil
        case "gray":
            .gray
        case "paleRed":
            Color.red.opacity(0.3)
        case "custom":
            customColor ?? Color.red.opacity(0.2)
        default: nil
        }
    }

    private func showTodayTriangleFromSettings() -> Bool {
        SharedSettings.showTodayTriangle
    }

    private func showDDayRingFromSettings() -> Bool {
        SharedSettings.showDDayRing
    }

    private func getMonthForRow(_ rowIndex: Int, columns: Int) -> Int {
        let grid = TimeGrid.onThisDevice
        let year = grid.day(of: entry.date).year
        let dayIndex = rowIndex * columns
        guard dayIndex < TimeGrid.daysInYear(year) else { return 0 }
        let target = grid.adding(days: dayIndex, to: CalendarDate(year: year, month: 1, day: 1)!)
        // Only show month number in the first row of each month
        return target.day <= columns ? target.month : 0
    }

    private func showTodayNoteStatus() -> Bool {
        // Only show in large widget
        entry.columns >= 21
    }

    @ViewBuilder
    private func weekendSeparatorOverlay(spacing: CGFloat, dotSize: CGFloat) -> some View {
        let grid = TimeGrid.onThisDevice
        let january1 = CalendarDate(year: grid.day(of: entry.date).year, month: 1, day: 1)!

        // 최적화: 필요한 경우에만 separator 계산
        let showSaturday = showSaturdaySeparatorFromSettings()
        let showSunday = showSundaySeparatorFromSettings()

        if showSaturday || showSunday {
            // Fix: GeometryReader 제거하고 Canvas 사용으로 성능 개선
            Canvas { context, _ in
                // 미리 계산된 좌표로 그리기
                for index in 0 ..< entry.meaningfulDots {
                    do {
                        let weekday = grid.weekday(of: grid.adding(days: index, to: january1))
                        let row = index / 21
                        let col = index % 21

                        // 범위 체크 추가
                        guard row < 18, col < 21 else { continue }

                        let xPos = CGFloat(col) * (dotSize + spacing)
                        let yPos = CGFloat(row) * (dotSize + spacing)

                        // 토요일 구분선
                        if weekday == 7, col > 0, showSaturday {
                            let path = Path { path in
                                path.move(to: CGPoint(x: xPos - spacing / 2, y: yPos))
                                path.addLine(to: CGPoint(x: xPos - spacing / 2, y: yPos + dotSize))
                            }
                            context.stroke(path, with: .color(separatorColor), lineWidth: 1)
                        }

                        // 일요일 구분선
                        if weekday == 1, col < 20, showSunday {
                            let path = Path { path in
                                path.move(to: CGPoint(x: xPos + dotSize + spacing / 2, y: yPos))
                                path.addLine(to: CGPoint(x: xPos + dotSize + spacing / 2, y: yPos + dotSize))
                            }
                            context.stroke(path, with: .color(separatorColor), lineWidth: 1)
                        }
                    }
                }
            }
        }
    }

    private var separatorColor: Color {
        if colorScheme == .light {
            return .gray.opacity(0.4)
        }
        return .gray.opacity(0.2)
    }

    private func showWeekendSeparatorsFromSettings() -> Bool {
        SharedSettings.showWeekendSeparators
    }

    private func showFirstDayLabelsFromSettings() -> Bool {
        SharedSettings.showFirstDayLabels
    }

    private var firstDayLabelColor: Color {
        if colorScheme == .light {
            return .gray.opacity(0.6)
        }
        return .gray.opacity(0.5)
    }

    private func showMonthIndicatorsFromSettings() -> Bool {
        SharedSettings.showMonthIndicators
    }

    private func showSaturdaySeparatorFromSettings() -> Bool {
        SharedSettings.showSaturdaySeparator
    }

    private func showSundaySeparatorFromSettings() -> Bool {
        SharedSettings.showSundaySeparator
    }

    private func getSeparatorColor() -> Color {
        SharedSettings.weekendSeparatorColor == "paleRed" ? Color.red.opacity(0.3) : .gray
    }

    @ViewBuilder
    private func getSeparatorView(height: CGFloat) -> some View {
        if SharedSettings.weekendSeparatorStyle == "dotted" {
            VStack(spacing: 2) {
                ForEach(0 ..< Int(height / 4), id: \.self) { _ in
                    Rectangle()
                        .fill(getSeparatorColor())
                        .frame(width: 1, height: 2)
                }
            }
        } else {
            Rectangle()
                .fill(getSeparatorColor())
                .frame(width: 1, height: height)
        }
    }
}

// MARK: - 작은 역삼각형 Shape

struct TriangleShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Year 위젯 본체

struct YearWidget: Widget {
    let kind: String = "YearWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: YearWidgetProvider()) { entry in
            YearWidgetEntryView(entry: entry)
        }
        .supportedFamilies([.systemLarge]) // Only Large widget
        .configurationDisplayName(WidgetStrings.localized("widget_year_displayname"))
        .description(WidgetStrings.localized("widget_year_description"))
    }
}
