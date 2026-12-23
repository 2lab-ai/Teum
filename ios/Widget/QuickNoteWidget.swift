import TeumCore
import TeumWidgetSupport
import SwiftUI
import WidgetKit

struct QuickNoteProvider: TimelineProvider {
    func placeholder(in _: Context) -> QuickNoteEntry {
        QuickNoteEntry(date: Date(), lastNote: nil, configuration: QuickNoteWidgetConfig())
    }

    func getSnapshot(in _: Context, completion: @escaping (QuickNoteEntry) -> Void) {
        let entry = QuickNoteEntry(
            date: Date(),
            lastNote: getLastNote(),
            configuration: getConfiguration()
        )
        completion(entry)
    }

    func getTimeline(in _: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let currentDate = Date()
        let entry = QuickNoteEntry(
            date: currentDate,
            lastNote: getLastNote(),
            configuration: getConfiguration()
        )

        // Update every 30 minutes
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 30, to: currentDate)!
        let timeline = Timeline(entries: [entry], policy: .after(nextUpdate))
        completion(timeline)
    }

    private func getLastNote() -> (text: String, date: Date, charCount: Int, hasAudio: Bool)? {
        WidgetData.lastNote().map { ($0.text, $0.date, $0.charCount, $0.hasAudioRecording) }
    }

    private func getConfiguration() -> QuickNoteWidgetConfig {
        QuickNoteWidgetConfig(showTemplates: false, defaultTemplate: nil, accentColor: "mono")
    }
}

struct QuickNoteEntry: TimelineEntry {
    let date: Date
    let lastNote: (text: String, date: Date, charCount: Int, hasAudio: Bool)?
    let configuration: QuickNoteWidgetConfig
}

struct QuickNoteWidgetEntryView: View {
    var entry: QuickNoteProvider.Entry
    @Environment(\.widgetFamily) var family

    var body: some View {
        switch family {
        case .systemSmall: SmallQuickNoteView(entry: entry)
        case .systemMedium: MediumQuickNoteView(entry: entry)
        case .systemLarge: LargeQuickNoteView(entry: entry)
        default: SmallQuickNoteView(entry: entry)
        }
    }
}

// MARK: - Small Widget View

struct SmallQuickNoteView: View {
    let entry: QuickNoteEntry
    @Environment(\.colorScheme) var colorScheme

    var body: some View {
        Link(destination: DeepLink.quickNote(template: nil).url) {
            ZStack {
                // Google Search-style background
                RoundedRectangle(cornerRadius: 24)
                    .fill(searchBarBackground)
                    .shadow(color: shadowColor, radius: 3, x: 0, y: 2)

                // Content
                HStack(spacing: 4) {
                    // Placeholder text, always whole. The first that fits: full size, a little smaller, two lines.
                    let prompt = WidgetStrings.localized("widget.quicknote.tap_to_write", comment: "Placeholder text for quick note widget")
                    ViewThatFits(in: .horizontal) {
                        Text(prompt).font(.system(size: 15)).lineLimit(1)
                        Text(prompt).font(.system(size: 13)).lineLimit(1)
                        Text(prompt).font(.system(size: 12)).lineLimit(1)
                        Text(prompt).font(.system(size: 15)).lineLimit(2)
                    }
                    .foregroundColor(placeholderTextColor)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // Writing icon
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(iconColor)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
            }
            .padding(8)
        }
    }

    // MARK: - Colors

    private var searchBarBackground: Color {
        if colorScheme == .dark {
            Color(white: 0.15)
        } else {
            Color.white
        }
    }

    private var shadowColor: Color {
        if colorScheme == .dark {
            Color.black.opacity(0.3)
        } else {
            Color.black.opacity(0.1)
        }
    }

    private var placeholderTextColor: Color {
        colorScheme == .dark ? Color(white: 0.6) : Color(white: 0.4)
    }

    private var iconColor: Color {
        colorScheme == .dark ? Color(white: 0.7) : Color(white: 0.3)
    }
}

// MARK: - Medium Widget View

struct MediumQuickNoteView: View {
    let entry: QuickNoteEntry

    var body: some View {
        VStack(spacing: 12) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(WidgetStrings.localized("widget.quicknote.title", comment: "Quick note widget title"))
                        .font(.headline)
                        .foregroundColor(.primary)

                    if let lastNote = entry.lastNote {
                        HStack(spacing: 4) {
                            Text(WidgetStrings.localizedWithNumber("widget.quicknote.chars_count", lastNote.charCount))

                            if lastNote.hasAudio {
                                Text("•")
                                Image(systemName: "mic.fill")
                                    .font(.system(size: 10))
                            }

                            Text("• \(formatTime(lastNote.date))")
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)
                    }
                }

                Spacer()

                Image(systemName: "square.and.pencil")
                    .font(.title2)
                    .foregroundColor(accentColor)
            }

            // Content or Templates
            if entry.configuration.showTemplates {
                HStack(spacing: 8) {
                    ForEach(getTemplates().prefix(4), id: \.id) { template in
                        Link(destination: DeepLink.quickNote(template: template.id).url) {
                            VStack(spacing: 4) {
                                Image(systemName: template.icon)
                                    .font(.title3)
                                    .foregroundColor(accentColor)

                                Text(template.shortTitle)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Color.secondary.opacity(0.1))
                            .cornerRadius(8)
                        }
                    }
                }
            } else if let lastNote = entry.lastNote {
                Text(lastNote.text)
                    .font(.caption)
                    .foregroundColor(.primary)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Link(destination: DeepLink.quickNote(template: nil).url) {
                    HStack {
                        Text(WidgetStrings.localized("widget.quicknote.tap_to_start", comment: "Tap to start writing prompt"))
                            .foregroundColor(.secondary)
                        Spacer()
                        Image(systemName: "arrow.right.circle.fill")
                            .foregroundColor(accentColor)
                    }
                    .padding()
                    .background(Color.secondary.opacity(0.1))
                    .cornerRadius(8)
                }
            }
        }
        .padding()
        .background(Color("WidgetBackground"))
    }

    var accentColor: Color {
        Color.primary
    }

    /// Time only for a note from today; date and time for an older one.
    func formatTime(_ date: Date) -> String {
        let formatter = WidgetLocalizationHelper.createDateFormatter()
        let grid = TimeGrid.onThisDevice
        if grid.day(of: date) != grid.day(of: Date()) { formatter.dateStyle = .short }
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    func getTemplates() -> [QuickNoteTemplateWidget] {
        [
            QuickNoteTemplateWidget(id: "grateful", shortTitle: WidgetStrings.localized("widget.quicknote.template.grateful", comment: "Grateful template"), icon: "heart.fill"),
            QuickNoteTemplateWidget(id: "accomplished", shortTitle: WidgetStrings.localized("widget.quicknote.template.done", comment: "Done template"), icon: "checkmark.circle.fill"),
            QuickNoteTemplateWidget(id: "learned", shortTitle: WidgetStrings.localized("widget.quicknote.template.learned", comment: "Learned template"), icon: "lightbulb.fill"),
            QuickNoteTemplateWidget(id: "feeling", shortTitle: WidgetStrings.localized("widget.quicknote.template.feeling", comment: "Feeling template"), icon: "face.smiling.fill"),
        ]
    }
}

// MARK: - Large Widget View

struct LargeQuickNoteView: View {
    let entry: QuickNoteEntry

    /// With four templates the rows share the height that is left, so the title and the write
    /// button stay inside the widget on every screen size.
    private var compact: Bool { entry.configuration.showTemplates }

    var body: some View {
        VStack(spacing: compact ? 8 : 16) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(WidgetStrings.localized("widget.quicknote.title", comment: "Quick note widget title"))
                        .font(.title2)
                        .fontWeight(.bold)

                    Text(formatDate(Date()))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                Image(systemName: "square.and.pencil")
                    .font(.largeTitle)
                    .foregroundColor(accentColor)
            }

            // Templates
            if entry.configuration.showTemplates {
                VStack(spacing: 6) {
                    ForEach(getTemplates(), id: \.id) { template in
                        Link(destination: DeepLink.quickNote(template: template.id).url) {
                            HStack {
                                Image(systemName: template.icon)
                                    .font(.title3)
                                    .foregroundColor(accentColor)
                                    .frame(width: 30)

                                Text(template.title)
                                    .font(.body)
                                    .foregroundColor(.primary)

                                Spacer()

                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal)
                            .frame(maxHeight: 44)
                            .background(Color.secondary.opacity(0.1))
                            .cornerRadius(10)
                        }
                    }
                }
            }

            // Recent Notes Preview
            if let lastNote = entry.lastNote {
                VStack(alignment: .leading, spacing: compact ? 4 : 8) {
                    HStack {
                        Text(WidgetStrings.localized("widget.quicknote.last_note", comment: "Last note label"))
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Spacer()

                        HStack(spacing: 4) {
                            Text(WidgetStrings.localizedWithNumber("widget.quicknote.chars_count", lastNote.charCount))
                                .font(.caption)
                                .foregroundColor(.secondary)

                            if lastNote.hasAudio {
                                Image(systemName: "mic.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }

                    Text(lastNote.text)
                        .font(.caption)
                        .foregroundColor(.primary)
                        .lineLimit(compact ? 1 : 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                        .padding(.vertical, compact ? 8 : 16)
                        .background(Color.secondary.opacity(0.05))
                        .cornerRadius(8)
                }
            }

            Spacer(minLength: 0)

            // Quick Action Button
            Link(destination: DeepLink.quickNote(template: nil).url) {
                HStack {
                    Text(WidgetStrings.localized("widget.quicknote.write_now", comment: "Write now button"))
                        .fontWeight(.medium)
                    Image(systemName: "arrow.right.circle.fill")
                }
                .foregroundColor(Color(UIColor.systemBackground))
                .padding(.horizontal)
                .padding(.vertical, compact ? 8 : 16)
                .frame(maxWidth: .infinity)
                .background(accentColor)
                .cornerRadius(12)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, compact ? 0 : 16)
        .background(Color("WidgetBackground"))
    }

    var accentColor: Color {
        Color.primary
    }

    func formatDate(_ date: Date) -> String {
        let formatter = WidgetLocalizationHelper.createDateFormatter()
        formatter.dateStyle = .long
        return formatter.string(from: date)
    }

    func getTemplates() -> [QuickNoteTemplateWidget] {
        [
            QuickNoteTemplateWidget(id: "grateful", title: WidgetStrings.localized("widget.quicknote.template.grateful.full", comment: "What I'm grateful for"), icon: "heart.fill"),
            QuickNoteTemplateWidget(id: "accomplished", title: WidgetStrings.localized("widget.quicknote.template.done.full", comment: "What I accomplished"), icon: "checkmark.circle.fill"),
            QuickNoteTemplateWidget(id: "learned", title: WidgetStrings.localized("widget.quicknote.template.learned.full", comment: "What I learned today"), icon: "lightbulb.fill"),
            QuickNoteTemplateWidget(id: "feeling", title: WidgetStrings.localized("widget.quicknote.template.feeling.full", comment: "How I'm feeling"), icon: "face.smiling.fill"),
        ]
    }
}

// MARK: - Supporting Types

struct QuickNoteTemplateWidget {
    let id: String
    let title: String
    let shortTitle: String
    let icon: String

    init(id: String, title: String, icon: String) {
        self.id = id
        self.title = title
        shortTitle = title
        self.icon = icon
    }

    init(id: String, shortTitle: String, icon: String) {
        self.id = id
        title = shortTitle
        self.shortTitle = shortTitle
        self.icon = icon
    }
}

// MARK: - Widget Configuration

struct QuickNoteWidget: Widget {
    let kind: String = "QuickNoteWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QuickNoteProvider()) { entry in
            QuickNoteWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(WidgetStrings.localized("widget.quicknote.display_name", comment: "Quick Note widget display name"))
        .description(WidgetStrings.localized("widget.quicknote.description", comment: "Quick Note widget description"))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Widget Preview

struct QuickNoteWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            QuickNoteWidgetEntryView(
                entry: QuickNoteEntry(
                    date: Date(),
                    lastNote: (
                        "Just finished a great workout! Feeling energized and ready for the day.",
                        Date(),
                        76,
                        false
                    ),
                    configuration: QuickNoteWidgetConfig()
                )
            )
            .previewContext(WidgetPreviewContext(family: .systemSmall))

            QuickNoteWidgetEntryView(
                entry: QuickNoteEntry(
                    date: Date(),
                    lastNote: nil,
                    configuration: QuickNoteWidgetConfig(showTemplates: true)
                )
            )
            .previewContext(WidgetPreviewContext(family: .systemMedium))

            QuickNoteWidgetEntryView(
                entry: QuickNoteEntry(
                    date: Date(),
                    lastNote: (
                        "Today was productive. Completed the new feature implementation and fixed several bugs. Team meeting went well.",
                        Date(),
                        115,
                        true
                    ),
                    configuration: QuickNoteWidgetConfig(showTemplates: true)
                )
            )
            .previewContext(WidgetPreviewContext(family: .systemLarge))
        }
    }
}
