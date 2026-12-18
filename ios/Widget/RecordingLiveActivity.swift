import ActivityKit
import AppIntents
import SwiftUI
import TeumWidgetSupport
import TeumCore
import WidgetKit

struct RecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingActivityAttributes.self) { context in
            let take = Take(context: context)
            HStack(spacing: 14) {
                take.badge.font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    take.title
                    take.timer.font(.system(.title2, design: .default).weight(.medium))
                }
                Spacer(minLength: 4)
                take.write
                take.stop
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .activityBackgroundTint(Color(white: 0.055))
            .activitySystemActionForegroundColor(.white)
            .widgetURL(DeepLink.quickNote(template: nil).url)
        } dynamicIsland: { context in
            let take = Take(context: context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 7) {
                        take.badge
                        take.title
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    take.timer.font(.system(.title3, design: .default).weight(.semibold))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        take.write
                        Text(WidgetStrings.localized("widget.quicknote.title")).font(.subheadline)
                        Spacer()
                        take.stop
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                take.badge
            } compactTrailing: {
                if context.state.phase.canStop && !context.isStale {
                    take.timer.font(.caption.weight(.semibold)).frame(width: 55)
                } else {
                    take.title.font(.caption2).frame(maxWidth: 78)
                }
            } minimal: {
                take.badge
            }
            .widgetURL(DeepLink.quickNote(template: nil).url)
            .keylineTint(take.color)
        }
    }
}

private struct Take {
    let context: ActivityViewContext<RecordingActivityAttributes>
    var phase: RecordingActivityAttributes.Phase { context.state.phase }

    var color: Color { context.isStale ? .white.opacity(0.7) : .white }

    private var symbol: String {
        if context.isStale { return "exclamationmark.circle.fill" }
        switch phase {
        case .recording: return "waveform"
        case .paused: return "pause.circle.fill"
        case .saving: return "arrow.down.circle.fill"
        case .saved: return "checkmark.circle.fill"
        case .failed, .notSaved: return "exclamationmark.circle.fill"
        }
    }

    var badge: some View {
        Image(systemName: symbol)
            .foregroundStyle(color)
            .symbolEffect(.variableColor.iterative, isActive: phase == .recording && !context.isStale)
            .accessibilityLabel(title)
    }

    var title: Text {
        let key = context.isStale ? "stale" : phase.rawValue
        return Text(WidgetStrings.localized("live.recording.\(key)"))
    }

    var timer: some View {
        let state = context.state
        return Text(timerInterval: state.started ... Date.distantFuture,
                    pauseTime: state.frozenAt, countsDown: false, showsHours: true)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .fixedSize()
    }

    @ViewBuilder var stop: some View {
        if phase.canStop {
            Button(intent: StopRecordingIntent(id: context.attributes.id)) {
                Image(systemName: "stop.fill")
                    .font(.body.weight(.bold))
                    .frame(width: 44, height: 44)
                    .background(Color.white, in: Circle())
                    .foregroundStyle(.black)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(WidgetStrings.localized("live.recording.stop"))
        }
    }

    var write: some View {
        Link(destination: DeepLink.quickNote(template: nil).url) {
            Image(systemName: "square.and.pencil")
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.13), in: Circle())
                .foregroundStyle(.white)
        }
        .accessibilityLabel(WidgetStrings.localized("widget.quicknote.title"))
    }
}
