import TeumApple
import SwiftUI

#if !EXTENSION
    /// Recording indicator UI component
    struct QuickNoteRecordingIndicator: View {
        let recordingPhase: RecordingPhase
        let recordingTime: TimeInterval
        let onStop: () -> Void
        @ObservedObject private var audioService = AudioRecordingService.shared

        var body: some View {
            HStack(spacing: 8) {
                if audioService.state == .recording {
                    Image(systemName: "waveform.circle.fill")
                        .symbolEffect(.variableColor.iterative, options: .repeating)
                        .foregroundStyle(Color.primary)
                        .font(.title3)
                } else if audioService.state == .paused {
                    Image(systemName: "pause.circle.fill")
                        .foregroundStyle(Color.secondary)
                        .font(.title3)
                }

                QuickNoteWaveformView(recordingPhase: recordingPhase)
                    .transition(.asymmetric(
                        insertion: .push(from: .top).combined(with: .opacity),
                        removal: .push(from: .bottom).combined(with: .opacity)
                    ))

                Text(formatDuration(recordingTime))
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundColor(.secondary)

                // Stop button with spinner during finishing phase
                ZStack {
                    if recordingPhase == .finishingEnd {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .primary))
                            .scaleEffect(0.8)
                            .frame(width: 44, height: 44)
                    } else {
                        Button(action: onStop) {
                            Image(systemName: "stop.circle.fill")
                                .foregroundColor(.primary)
                                .font(.system(size: 24))
                        }
                        .accessibilityLabel(Text("note.stop"))
                        .disabled(recordingPhase == .finishingEnd)
                    }
                }
                .frame(width: 44, height: 44) // Fixed frame to prevent layout shift
            }
        }

        private func formatDuration(_ time: TimeInterval) -> String {
            let minutes = Int(time) / 60
            let seconds = Int(time) % 60
            return String(format: "%d:%02d", minutes, seconds)
        }
    }
#endif
