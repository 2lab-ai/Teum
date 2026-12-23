import AppIntents
import TeumWidgetSupport
import TeumCore
import os.log
import SwiftUI
import WidgetKit

// MARK: - 위젯에서 표시할 Entry

struct DDayWidgetEntry: TimelineEntry {
    let date: Date
    let dday: DDay?
    let daysLeft: Int?
}

// MARK: - 위젯에서 사용할 Intent 정의

/// 위젯 설정에서 D-Day를 동적으로 선택할 수 있도록 하는 Intent
struct DDayWidgetConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "D-Day 위젯" // 일단 기본값
    static var description = IntentDescription("표시할 D-Day를 선택합니다.")

    @Parameter(
        title: "D-Day",
        optionsProvider: DDayOptionsProvider()
    )
    var selectedDDay: DDayEntity? // AppIntent.swift 등에 정의된 DDayEntity 사용

    // D-Day 목록 동적 제공
    struct DDayOptionsProvider: DynamicOptionsProvider {
        func results() async throws -> [DDayEntity] {
            WidgetData.ddays().map { DDayEntity(id: $0.id, title: $0.title, date: $0.date) }
        }
    }
}

// MARK: - AppIntentTimelineProvider

/// Intent 값에 따라 타임라인(Entry)을 구성하는 Provider
struct DDayWidgetProvider: AppIntentTimelineProvider {
    typealias Intent = DDayWidgetConfiguration

    func placeholder(in _: Context) -> DDayWidgetEntry {
        WidgetPerformanceProfiler.measure(operation: "DDayWidget_placeholder", widgetKind: "DDayWidget") {
            // Creating placeholder entry
            WidgetPerformanceProfiler.logMemoryUsage(operation: "placeholder_start")

            // 안전한 기본값으로 placeholder 제공
            let sampleDDay = DDay(
                id: UUID(),
                title: WidgetStrings.localized("widget_dday_sample", comment: ""),
                date: Date().addingTimeInterval(86400 * 7) // 7일 후
            )
            let entry = DDayWidgetEntry(date: Date(), dday: sampleDDay, daysLeft: 7)

            WidgetPerformanceProfiler.logMemoryUsage(operation: "placeholder_end")
            return entry
        }
    }

    func snapshot(for _: DDayWidgetConfiguration, in _: Context) async -> DDayWidgetEntry {
        WidgetPerformanceProfiler.measure(operation: "DDayWidget_snapshot", widgetKind: "DDayWidget") {
            // Creating snapshot entry
            WidgetPerformanceProfiler.logMemoryUsage(operation: "snapshot_start")

            // Xcode 미리보기 등에서만 사용되는 샘플
            let sampleDDay = DDay(
                id: UUID(),
                title: WidgetStrings.localized("widget_dday_sample", comment: ""), // "예시 D-Day"
                date: Date().addingTimeInterval(86400 * 3)
            )
            let entry = DDayWidgetEntry(date: Date(), dday: sampleDDay, daysLeft: 3)

            WidgetPerformanceProfiler.logMemoryUsage(operation: "snapshot_end")
            return entry
        }
    }

    func timeline(for configuration: DDayWidgetConfiguration, in _: Context) async -> Timeline<DDayWidgetEntry> {
        WidgetPerformanceProfiler.measure(operation: "DDayWidget_timeline", widgetKind: "DDayWidget") {
            // Starting timeline generation
            WidgetPerformanceProfiler.logMemoryUsage(operation: "timeline_start")

            // 사용자가 위젯 설정에서 고른 D-Day
            let selectedID = configuration.selectedDDay?.id

            let ddays = WidgetData.ddays()

            let selectedDDay = selectedID != nil ? ddays.first { $0.id == selectedID } : nil
            // Selected DDay for timeline

            let now = Date()
            let grid = TimeGrid.onThisDevice
            let daysLeft = selectedDDay?.daysRemaining(from: now, grid: grid)

            WidgetPerformanceProfiler.logMemoryUsage(operation: "timeline_calculations_done")

            let entry = DDayWidgetEntry(date: now, dday: selectedDDay, daysLeft: daysLeft)

            // 다음 자정에 다시 그린다 (일광 절약 시간의 23·25시간 날 포함).
            let nextUpdate = grid.dayInterval(containing: now).end

            // Next update scheduled
            let timeline = Timeline(entries: [entry], policy: .after(nextUpdate))

            WidgetPerformanceProfiler.logMemoryUsage(operation: "timeline_end")
            // Timeline completed successfully

            return timeline
        }
    }
}

// MARK: - DDayWidgetEntryView

struct DDayWidgetEntryView: View {
    let entry: DDayWidgetEntry

    var body: some View {
        SafeWidgetView(widgetName: "D-Day") {
            actualContent
        }
    }

    private var actualContent: some View {
        DDayWidgetContentView(entry: entry)
    }
}

struct DDayWidgetContentView: View {
    let entry: DDayWidgetEntry

    // 남은/지난 일수를 표시할 문자열
    private var dayText: String {
        guard entry.dday != nil, let daysLeft = entry.daysLeft else {
            return WidgetStrings.localized("widget_dday_none", comment: "") // "D-day 없음"
        }
        return DDay.label(daysRemaining: daysLeft)
    }

    // D-Day 제목
    private var dayTitle: String {
        let title = entry.dday?.title ?? WidgetStrings.localized("widget_dday_no_title", comment: "") // "제목 없음"
        if entry.dday == nil {
            // No DDay data available
        }
        return title
    }

    // yyyy.MM.dd 형식의 날짜 문자열 - 최적화된 DateFormatter 재사용
    private func formatDate(_ date: Date) -> String {
        enum DateFormatterCache {
            static let formatter: DateFormatter = {
                let formatter = DateFormatter()
                formatter.locale = WidgetLocalizationHelper.appLocale
                formatter.dateFormat = "yyyy.MM.dd"
                return formatter
            }()
        }
        return DateFormatterCache.formatter.string(from: date)
    }

    private var color: Color? {
        entry.dday?.color.map(Color.init)
    }

    private var dayDate: String {
        guard let date = entry.dday?.date else {
            return "--.--.--"
        }
        return formatDate(date)
    }

    var body: some View {
        ZStack {
            VStack(spacing: 8) {
                ZStack(alignment: .topLeading) {
                    // The first that fits: full size, a little smaller, then two lines.
                    ViewThatFits(in: .horizontal) {
                        Text(dayTitle).font(.headline).lineLimit(1)
                        Text(dayTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(dayTitle).font(.footnote.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.85)
                    }
                    .foregroundColor(.primary)
                    .frame(maxWidth: .infinity, alignment: .center) // 텍스트를 중앙 정렬로 고정
                    if let color {
                        Circle()
                            .frame(width: 14, height: 14)
                            .foregroundColor(color)
                            .offset(x: -8, y: -13) // Circle을 제목 첫 줄 왼쪽 위로
                    }
                }

                // 2) 남은/지난 일수 크게 표시
                Text(dayText)
                    .font(.system(size: 24, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundColor(.primary)

                // 3) 해당 날짜를 아래쪽에 회색으로
                Text(dayDate)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical)
            .multilineTextAlignment(.center)
        }
        // D-Day가 있을 때만 탭하면 그 D-Day를 연다
        .widgetURL(entry.dday.map { DeepLink.dday($0.id).url })
    }
}

// MARK: - DDayWidget

struct DDayWidget: Widget {
    let kind: String = "DDayWidget"

    var body: some WidgetConfiguration {
        // AppIntentConfiguration 사용 -> 위젯 편집화면에서 개별 설정
        AppIntentConfiguration(
            kind: kind,
            intent: DDayWidgetConfiguration.self,
            provider: DDayWidgetProvider()
        ) { entry in
            DDayWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(WidgetStrings.localized("widget_dday_displayname"))
        .description(WidgetStrings.localized("widget_dday_description"))
        .supportedFamilies([.systemSmall])
        // .supportedFamilies([.systemSmall, .systemMedium])
    }
}
