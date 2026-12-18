import TeumApple
import SwiftUI

#if !EXTENSION
    /// Recording indicator UI component
    struct QuickNoteRecordingIndicator: View {
        let recordingPhase: RecordingPhase
        let recordingTime: TimeInterval
        let onStop: () -> Void
        @State private var isAnimating = false

        var body: some View {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 16, height: 16)
                    .scaleEffect(isAnimating ? 1.2 : 1.0)
                    .animation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true), value: isAnimating)
                    .padding(.horizontal, 4)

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
                            .progressViewStyle(CircularProgressViewStyle(tint: .red))
                            .scaleEffect(0.8)
                            .frame(width: 24, height: 24)
                    } else {
                        Button(action: onStop) {
                            Image(systemName: "stop.circle.fill")
                                .foregroundColor(.red)
                                .font(.system(size: 24))
                        }
                        .disabled(recordingPhase == .finishingEnd)
                    }
                }
                .frame(width: 24, height: 24) // Fixed frame to prevent layout shift
            }
            .onAppear {
                isAnimating = true
            }
            .onDisappear {
                isAnimating = false
            }
        }

        private func formatDuration(_ time: TimeInterval) -> String {
            let minutes = Int(time) / 60
            let seconds = Int(time) % 60
            return String(format: "%d:%02d", minutes, seconds)
        }
    }
#endif
