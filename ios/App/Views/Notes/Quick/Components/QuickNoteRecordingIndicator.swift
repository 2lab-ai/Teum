import TeumApple
import SwiftUI

#if !EXTENSION
    /// Quick capture and the editor render the same live stream. The editor
    /// keeps its stop button in the original toolbar position.
    struct QuickNoteRecordingIndicator: View {
        let recordingPhase: RecordingPhase
        let recordingTime: TimeInterval
        let onStop: (() -> Void)?
        @ObservedObject private var audio = AudioRecordingService.shared
        @ObservedObject private var speech = SpeechRecognitionService.shared
        @Environment(\.dynamicTypeSize) private var typeSize

        private var status: LocalizedStringKey {
            if recordingPhase == .finishingEnd { return "voice.saving" }
            if audio.state == .paused { return "voice.paused" }
            if audio.lowInput { return "voice.lowInput" }
            switch speech.preview.state {
            case .preparing: return "voice.preparing"
            case .listening: return "voice.live"
            case .permissionRequired: return "voice.permission"
            case .unavailable: return "voice.unavailable"
            case .paused: return "voice.paused"
            }
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Button {
                        if audio.state == .paused { audio.resumeRecording() }
                        else { audio.pauseRecording() }
                    } label: {
                        Image(systemName: audio.state == .paused ? "play.fill" : "pause.fill")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(audio.state == .paused ? Text("voice.resume") : Text("voice.pause"))
                    .accessibilityIdentifier("voice.pauseResume")
                    .disabled(recordingPhase != .recording)

                    QuickNoteWaveformView(recordingPhase: recordingPhase)
                        .frame(minWidth: 24)
                        .accessibilityHidden(true)
                    Text(verbatim: formatDuration(recordingTime))
                        .font(.subheadline.monospacedDigit().weight(.medium))
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .accessibilityIdentifier("voice.elapsed")

                    if let onStop {
                        if recordingPhase == .finishingEnd {
                            ProgressView().frame(width: 44, height: 44)
                        } else {
                            Button(action: onStop) {
                                Image(systemName: "stop.fill")
                                    .font(.body)
                                    .foregroundStyle(Color("backgroundPrimary"))
                                    .frame(width: 36, height: 36)
                                    .background(Color.primary, in: Circle())
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("note.stop"))
                            .accessibilityIdentifier("voice.stop")
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    #if TEUM_CAPTURE && targetEnvironment(simulator)
                    if ProcessInfo.processInfo.arguments.contains("--teum-voice-fixture") {
                        Text("voice.fixture").font(.caption.bold())
                    }
                    #endif
                    Text(status)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("voice.status")
                    if !speech.preview.text.isEmpty {
                        Text(verbatim: String(speech.preview.text.suffix(160)))
                            .font(.body)
                            .lineLimit(typeSize.isAccessibilitySize ? 2 : 3)
                            .truncationMode(.head)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("voice.partial")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 9)
            }
        }

        private func formatDuration(_ time: TimeInterval) -> String {
            let seconds = Int(max(0, time))
            return String(format: "%d:%02d", seconds / 60, seconds % 60)
        }
    }
#endif
