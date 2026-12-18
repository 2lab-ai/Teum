import AppIntents
import TeumWidgetSupport
import SwiftUI
import WidgetKit

enum QuickNoteIntentError: Error {
    case invalidURL
}

// MARK: - Quick Note Configuration Intent

struct QuickNoteConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Configure Quick Note"
    static var description = IntentDescription("Configure your quick note widget preferences")

    @Parameter(title: "Show Templates", default: true)
    var showTemplates: Bool

    @Parameter(title: "Default Template")
    var defaultTemplate: QuickNoteTemplateOption?

    @Parameter(title: "Widget Style", default: .minimal)
    var widgetStyle: QuickNoteWidgetStyle?
}

// MARK: - Template Options

enum QuickNoteTemplateOption: String, AppEnum {
    case none
    case grateful
    case accomplished
    case learned
    case feeling

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Template"
    static var caseDisplayRepresentations: [QuickNoteTemplateOption: DisplayRepresentation] = [
        .none: "No Template",
        .grateful: "Grateful For",
        .accomplished: "Accomplished",
        .learned: "Learned Today",
        .feeling: "How I'm Feeling",
    ]
}

// MARK: - Widget Style Options

enum QuickNoteWidgetStyle: String, AppEnum {
    case minimal
    case colorful
    case elegant

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Widget Style"
    static var caseDisplayRepresentations: [QuickNoteWidgetStyle: DisplayRepresentation] = [
        .minimal: "Minimal",
        .colorful: "Colorful",
        .elegant: "Elegant",
    ]
}

// MARK: - Enhanced Quick Note Provider with Configuration

struct ConfigurableQuickNoteProvider: AppIntentTimelineProvider {
    typealias Intent = QuickNoteConfigurationIntent
    typealias Entry = QuickNoteConfigEntry

    func placeholder(in _: Context) -> QuickNoteConfigEntry {
        QuickNoteConfigEntry(
            date: Date(),
            lastNote: nil,
            configuration: QuickNoteWidgetConfig(
                showTemplates: true,
                defaultTemplate: nil,
                accentColor: "blue"
            ),
            style: QuickNoteWidgetStyle.minimal
        )
    }

    func snapshot(for configuration: QuickNoteConfigurationIntent, in _: Context) async -> QuickNoteConfigEntry {
        let entry = QuickNoteConfigEntry(
            date: Date(),
            lastNote: getLastNote(),
            configuration: convertToWidgetConfig(configuration),
            style: configuration.widgetStyle ?? .minimal
        )
        return entry
    }

    func timeline(
        for configuration: QuickNoteConfigurationIntent,
        in _: Context
    ) async -> Timeline<QuickNoteConfigEntry> {
        let currentDate = Date()
        let entry = QuickNoteConfigEntry(
            date: currentDate,
            lastNote: getLastNote(),
            configuration: convertToWidgetConfig(configuration),
            style: configuration.widgetStyle ?? .minimal
        )

        // Update every 30 minutes
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 30, to: currentDate)!
        return Timeline(entries: [entry], policy: .after(nextUpdate))
    }

    private func getLastNote() -> (text: String, date: Date, charCount: Int, hasAudio: Bool)? {
        WidgetData.lastNote().map { ($0.text, $0.date, $0.charCount, $0.hasAudioRecording) }
    }

    private func convertToWidgetConfig(_ intent: QuickNoteConfigurationIntent) -> QuickNoteWidgetConfig {
        QuickNoteWidgetConfig(
            showTemplates: intent.showTemplates,
            defaultTemplate: intent.defaultTemplate?.rawValue,
            accentColor: getAccentColorForStyle(intent.widgetStyle ?? .minimal)
        )
    }

    private func getAccentColorForStyle(_ style: QuickNoteWidgetStyle) -> String {
        switch style {
        case .minimal:
            "blue"
        case .colorful:
            "purple"
        case .elegant:
            "black"
        }
    }
}

// MARK: - Enhanced Entry with Style

struct QuickNoteConfigEntry: TimelineEntry {
    let date: Date
    let lastNote: (text: String, date: Date, charCount: Int, hasAudio: Bool)?
    let configuration: QuickNoteWidgetConfig
    let style: QuickNoteWidgetStyle
}

// MARK: - Configurable Widget Definition

struct ConfigurableQuickNoteWidget: Widget {
    let kind: String = "QuickNoteWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: QuickNoteConfigurationIntent.self,
            provider: ConfigurableQuickNoteProvider()
        ) { entry in
            QuickNoteConfigurableEntryView(entry: entry)
        }
        .configurationDisplayName(WidgetStrings.localized("widget.quicknote.display_name"))
        .description(WidgetStrings.localized("widget.quicknote.description"))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Configurable Entry View

struct QuickNoteConfigurableEntryView: View {
    var entry: ConfigurableQuickNoteProvider.Entry
    @Environment(\.widgetFamily) var family

    var body: some View {
        // Reuse existing views but with style modifications
        switch family {
        case .systemSmall: SmallQuickNoteView(entry: convertToBasicEntry())
            .modifier(StyleModifier(style: entry.style))
        case .systemMedium: MediumQuickNoteView(entry: convertToBasicEntry())
            .modifier(StyleModifier(style: entry.style))
        case .systemLarge: LargeQuickNoteView(entry: convertToBasicEntry())
            .modifier(StyleModifier(style: entry.style))
        default: SmallQuickNoteView(entry: convertToBasicEntry())
            .modifier(StyleModifier(style: entry.style))
        }
    }

    private func convertToBasicEntry() -> QuickNoteEntry {
        QuickNoteEntry(
            date: entry.date,
            lastNote: entry.lastNote,
            configuration: entry.configuration
        )
    }
}

// MARK: - Style Modifier

struct StyleModifier: ViewModifier {
    let style: QuickNoteWidgetStyle

    func body(content: Content) -> some View {
        switch style {
        case .minimal: content
        case .colorful: content
            .background(
                LinearGradient(
                    colors: [Color.purple.opacity(0.1), Color.blue.opacity(0.1)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .elegant: content
            .background(Color.black.opacity(0.05))
        }
    }
}

// MARK: - Widget Bundle Update

extension WidgetBundle {
    // The ConfigurableQuickNoteWidget should be added to the widget bundle
    // instead of the basic QuickNoteWidget
}
