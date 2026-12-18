import TeumCore
import TeumWidgetSupport
import os.log
import SwiftUI
import WidgetKit


// MARK: - Day 위젯 Entry

struct DayWidgetEntry: TimelineEntry {
    let date: Date
    let filledCount: Int
    let totalCount: Int
    let todayNotes: [DayNote]
    let hourlyNoteCounts: [Int] // 시간대별 노트 갯수 (0-23시)
    let currentStreak: Int // 현재 연속 작성 일수
    let hasMemories: Bool // 오늘의 추억 여부
    let audioNoteCount: Int // 오디오가 포함된 노트 수
    let totalAudioDuration: TimeInterval // 전체 오디오 길이
}

// MARK: - Day 위젯 Provider

struct DayWidgetProvider: TimelineProvider {
    // 위젯 크기별 총 도트 수 정의
    private func totalDots(family: WidgetFamily) -> Int {
        switch family {
        case .systemSmall: 24 // 6x4, 각 원은 1시간
        case .systemMedium: 96 // 24x4, 각 원은 15분
        case .systemLarge: 96 // 24x4, 각 원은 15분
        default: 24 // 기본값
        }
    }

    /// Filled dots = slots already begun today (TimeGrid, wall clock): 24 one-hour dots on the
    /// small widget, 96 quarter-hour dots otherwise.
    private func filledDots(at date: Date, family: WidgetFamily) -> Int {
        let minutesPerSlot = totalDots(family: family) == 24 ? 60 : TimeGrid.minutesPerSlot
        return TimeGrid.onThisDevice.daySlot(of: date, minutesPerSlot: minutesPerSlot)
    }

    func placeholder(in context: Context) -> DayWidgetEntry {
        WidgetPerformanceProfiler.measure(operation: "DayWidget_placeholder", widgetKind: "DayWidget") {
            // Creating placeholder entry
            WidgetPerformanceProfiler.logMemoryUsage(operation: "placeholder_start")

            let total = totalDots(family: context.family)
            let sampleNote = DayNote(id: UUID(), date: Date(), text: "Sample note")
            let sampleHourlyCounts = Array(repeating: 0, count: 24)
            // 안전한 기본값 제공
            let entry = DayWidgetEntry(
                date: Date(),
                filledCount: max(0, total / 2),
                totalCount: max(1, total),
                todayNotes: [sampleNote],
                hourlyNoteCounts: sampleHourlyCounts,
                currentStreak: 7,
                hasMemories: false,
                audioNoteCount: 0,
                totalAudioDuration: 0
            )

            WidgetPerformanceProfiler.logMemoryUsage(operation: "placeholder_end")
            return entry
        }
    }

    /// The real entry for `date`, from one read of the stored notes (`WidgetData`).
    private func entry(at date: Date, family: WidgetFamily) -> DayWidgetEntry {
        let notes = WidgetData.notes()
        let grid = TimeGrid.onThisDevice
        let today = grid.dayInterval(containing: date)
        let todayNotes = notes
            .filter { $0.date >= today.start && $0.date < today.end }
            .sorted { $0.date > $1.date }

        // 96 quarter-hour slots (TimeGrid wall-clock slots)
        var slotCounts = Array(repeating: 0, count: TimeGrid.slotsPerDay)
        for note in todayNotes {
            slotCounts[grid.daySlot(of: note.date)] += 1
        }

        let audioNotes = todayNotes.filter(\.hasAudioRecording)
        return DayWidgetEntry(
            date: date,
            filledCount: filledDots(at: date, family: family),
            totalCount: max(1, totalDots(family: family)),
            todayNotes: todayNotes,
            hourlyNoteCounts: slotCounts,
            currentStreak: Streak(notes: notes, today: date, grid: grid).currentStreak,
            hasMemories: Self.hasMemories(on: date, in: notes, grid: grid),
            audioNoteCount: audioNotes.count,
            // Estimate: 30 seconds per recording (the widget does not read recording metadata)
            totalAudioDuration: Double(audioNotes.reduce(0) { $0 + ($1.audioRecordingIds?.count ?? 0) }) * 30
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (DayWidgetEntry) -> Void) {
        completion(entry(at: Date(), family: context.family))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DayWidgetEntry>) -> Void) {
        let now = Date()
        // Draw again when the next 15-minute slot begins
        let nextUpdate = now.addingTimeInterval(Double(TimeGrid.minutesPerSlot * 60))
        completion(Timeline(entries: [entry(at: now, family: context.family)], policy: .after(nextUpdate)))
    }

    /// A note from an earlier year on the same month and day (one day either side).
    private static func hasMemories(on date: Date, in notes: [DayNote], grid: TimeGrid) -> Bool {
        let target = grid.day(of: date)
        return notes.contains { note in
            let day = grid.day(of: note.date)
            return day.year < target.year && day.month == target.month && abs(day.day - target.day) <= 1
        }
    }
}

// MARK: - Day 위젯 View

struct DayWidgetEntryView: View {
    let entry: DayWidgetEntry

    var body: some View {
        SafeWidgetView(widgetName: "Day") {
            actualContent
        }
    }

    private var actualContent: some View {
        DayWidgetContentView(entry: entry)
    }
}

// MARK: - 최적화된 DayDot 컴포넌트

struct DayDotView: View {
    let index: Int
    let filledCount: Int
    let noteCount: Int
    let dotSize: CGFloat
    let disabledColor: Color

    @Environment(\.widgetRenderingMode) var renderingMode
    @Environment(\.colorScheme) var colorScheme

    var body: some View {
        ZStack {
            // Background dot based on time progress
            Circle()
                .frame(width: dotSize, height: dotSize)
                .foregroundColor(index < filledCount ? .primary : disabledColor)

            // Distinguish notes from elapsed slots with a high-contrast ring.
            if noteCount > 0 {
                Circle()
                    .fill(Color.primary)
                    .overlay(Circle().strokeBorder(Color(UIColor.systemBackground), lineWidth: max(0.75, dotSize * 0.08)))
                    .overlay(Circle().stroke(Color.primary, lineWidth: max(1, dotSize * 0.1)))
                    .frame(width: dotSize, height: dotSize)

                // Note count inside dot
                if noteCount > 1 {
                    Text("\(noteCount)")
                        .font(.system(size: dotSize * 0.4, weight: .bold))
                        .foregroundColor(Color(UIColor.systemBackground))
                }
            }
        }
    }
}

struct DayWidgetContentView: View {
    let entry: DayWidgetEntry

    @Environment(\.widgetFamily) var family

    @Environment(\.colorScheme) var colorScheme
    @Environment(\.widgetRenderingMode) var renderingMode

    private var disabledColor: Color {
        if colorScheme == .light {
            return .gray.opacity(0.2)
        }
        return .gray.opacity(0.3)
    }

    // Family별 열 수
    private var columnsCount: Int {
        switch family {
        case .systemSmall: 6 // 6x4
        case .systemMedium: 16 // 16x6 (each row = 4 hours)
        case .systemLarge: 16 // 16x6 (each row = 4 hours)
        default: 6
        }
    }

    var body: some View {
        GeometryReader { geo in
            let padding: CGFloat = family == .systemMedium ? 12 : 12
            let spacing: CGFloat = family == .systemMedium ? 3 : 6
            let verticalSpacing: CGFloat = family == .systemMedium ? 4 : 8

            VStack(alignment: .leading, spacing: verticalSpacing) {
                // 상단: 제목과 진행률
                HStack {
                    HStack(spacing: 8) {
                        Text(WidgetStrings.localized("widget_day_displayname")) // "Day"
                            .font(.system(size: fontSize(), weight: .semibold))
                            .foregroundColor(.primary)

                        // Removed memory indicator - simplified per TO-BE spec

                        // Streak indicator - only for Medium and Large
                        if family != .systemSmall, entry.currentStreak > 0 {
                            HStack(spacing: 4) {
                                Text("🔥")
                                    .font(.system(size: fontSize() * 0.8))
                                Text("\(entry.currentStreak)")
                                    .font(.system(size: fontSize() * 0.8, weight: .bold, design: .rounded))
                                    .foregroundColor(.primary)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.1))
                            .cornerRadius(6)
                        }
                    }

                    Spacer()
                    let percentage = Int(Double(entry.filledCount) / Double(entry.totalCount) * 100)
                    Text("\(percentage)%")
                        .font(.system(size: fontSize(), weight: .regular))
                        .foregroundColor(.secondary)
                }

                // Grid view for all sizes
                let availableWidth = geo.size.width - 2 * padding - spacing * CGFloat(columnsCount - 1)
                let dotSize = family == .systemMedium ?
                    max(5, min(10, availableWidth / CGFloat(columnsCount))) :
                    max(8, min(20, availableWidth / CGFloat(columnsCount)))

                // For Large widget, show grid and recent notes
                if family == .systemLarge {
                    VStack(spacing: 12) {
                        // Grid section (same as Medium)
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.fixed(dotSize), spacing: spacing), count: columnsCount),
                            spacing: spacing
                        ) {
                            ForEach(0 ..< entry.totalCount, id: \.self) { index in
                                DayDotView(
                                    index: index,
                                    filledCount: entry.filledCount,
                                    noteCount: getNoteCountForTimeSlot(index: index, family: family),
                                    dotSize: dotSize,
                                    disabledColor: disabledColor
                                )
                            }
                        }

                        // Recent notes section
                        if !entry.todayNotes.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(WidgetStrings.localized("widget.day.recent_notes", comment: "Recent notes header"))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .padding(.horizontal, 4)

                                VStack(alignment: .leading, spacing: 6) {
                                    ForEach(entry.todayNotes.prefix(2), id: \.id) { note in
                                        HStack(alignment: .top, spacing: 8) {
                                            Text(timeString(from: note.date))
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                                .frame(width: 40, alignment: .leading)

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(note.text)
                                                    .font(.caption)
                                                    .foregroundColor(.primary)
                                                    .lineLimit(2)
                                                    .multilineTextAlignment(.leading)

                                                if note.hasAudioRecording {
                                                    HStack(spacing: 4) {
                                                        Image(systemName: "mic.fill")
                                                            .font(.system(size: 8))
                                                            .foregroundColor(.primary)
                                                        Text(WidgetStrings.localized("widget.day.audio", comment: "Audio indicator"))
                                                            .font(.system(size: 9))
                                                            .foregroundColor(.primary)
                                                    }
                                                }
                                            }
                                            Spacer()
                                        }
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 6)
                                        .background(Color.primary.opacity(0.05))
                                        .cornerRadius(6)
                                    }

                                    if entry.todayNotes.count > 2 {
                                        Text(WidgetStrings.localizedWithNumber("widget.day.more_notes", entry.todayNotes.count - 2))
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                            .padding(.horizontal, 4)
                                    }
                                }
                            }
                        }

                        Spacer(minLength: 0)
                    }
                } else {
                    // Small and Medium widgets - just show grid
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(dotSize), spacing: spacing), count: columnsCount),
                              spacing: spacing)
                    {
                        ForEach(0 ..< entry.totalCount, id: \.self) { index in
                            DayDotView(
                                index: index,
                                filledCount: entry.filledCount,
                                noteCount: getNoteCountForTimeSlot(index: index, family: family),
                                dotSize: dotSize,
                                disabledColor: disabledColor
                            )
                        }
                    }
                    .frame(maxHeight: .infinity)
                }

                // Footer with left/right alignment
                HStack {
                    // Left: Note count
                    Text(WidgetStrings.localizedPlural(singular: "widget.day.note_count_single", plural: "widget.day.note_count_plural", count: entry.todayNotes.count))
                        .font(.caption2)
                        .foregroundColor(.secondary)

                    Spacer()

                    // Right: Audio count
                    HStack(spacing: 4) {
                        Text("🎙")
                            .font(.caption2)
                        Text("\(entry.audioNoteCount)")
                            .font(.caption2)
                            .foregroundColor(entry.audioNoteCount > 0 ? .primary : .secondary)
                    }
                }
            }
            .padding(padding)
        }
        // Split tap actions for Medium and Large widgets
        .background(
            Group {
                if family == .systemMedium || family == .systemLarge {
                    HStack(spacing: 0) {
                        // Left half - text note
                        Link(destination: DeepLink.quickNote(template: nil).url) {
                            Color.clear
                        }
                        // Right half - voice note
                        Link(destination: DeepLink.voiceNote.url) {
                            Color.clear
                        }
                    }
                } else {
                    // Small widget - single tap for text note
                    Link(destination: DeepLink.quickNote(template: nil).url) {
                        Color.clear
                    }
                }
            }
        )
    }

    private func timeString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = WidgetLocalizationHelper.appLocale
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60

        if minutes > 0 {
            return "\(minutes)m"
        } else {
            return "\(seconds)s"
        }
    }

    // 시간 슬롯에 해당하는 노트 갯수 계산 - 최적화된 버전
    private func getNoteCountForTimeSlot(index: Int, family: WidgetFamily) -> Int {
        // Small 위젯은 시간당 카운트, Medium/Large는 15분 단위 카운트
        if family == .systemSmall {
            // Small: 시간 단위 (hourlyNoteCounts는 시간당 집계로 변경 필요)
            let hour = index
            guard hour >= 0, hour < 24 else { return 0 }
            // hourlyNoteCounts가 15분 단위로 저장되어 있으므로 해당 시간의 4개 구간 합산
            let startInterval = hour * 4
            let endInterval = min(startInterval + 4, entry.hourlyNoteCounts.count)
            var totalCount = 0
            for index in startInterval ..< endInterval {
                totalCount += entry.hourlyNoteCounts[index]
            }
            return totalCount
        } else {
            // Medium/Large: 15분 단위 직접 사용
            guard index >= 0, index < entry.hourlyNoteCounts.count else {
                return 0
            }
            return entry.hourlyNoteCounts[index]
        }
    }

    // 위젯 크기에 따른 글자 크기
    private func fontSize() -> CGFloat {
        switch family {
        case .systemSmall: 16
        case .systemMedium: 16
        case .systemLarge: 20
        default: 16
        }
    }
}

// MARK: - Day 위젯 본체

struct DayWidget: Widget {
    let kind: String = "DayWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DayWidgetProvider()) { entry in
            DayWidgetEntryView(entry: entry)
        }
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .configurationDisplayName(WidgetStrings.localized("widget_day_displayname"))
        .description(WidgetStrings.localized("widget_day_description"))
    }
}
