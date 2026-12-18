import TeumApple
import SwiftUI

#if !EXTENSION

    // MARK: - Recording Phase

    public enum RecordingPhase {
        case idle
        case preparingStart
        case recording
        case finishingEnd
    }

    struct QuickNoteWaveformView: View {
        let recordingPhase: RecordingPhase
        private let audioService = AudioRecordingService.shared

        // New initializer with phase
        init(recordingPhase: RecordingPhase) {
            self.recordingPhase = recordingPhase
        }

        // Store audio levels history - dynamically sized
        @State private var audioLevels: [Float] = []
        @State private var currentAudioLevel: Float = -160

        // Constants for visual design
        private let barWidth: CGFloat = 2
        private let barSpacing: CGFloat = 2
        private let maxBarHeight: CGFloat = 20
        private let minBarHeight: CGFloat = 1

        var body: some View {
            HStack(spacing: 0) {
                // Waveform visualization
                GeometryReader { geometry in
                    Canvas { context, size in
                        // Calculate how many bars can fit in the available width
                        let totalBarWidth = barWidth + barSpacing
                        let availableWidth = size.width
                        let barCount = Int(availableWidth / totalBarWidth)

                        let centerY = size.height / 2

                        // Only draw if we have matching audio levels
                        guard audioLevels.count == barCount else { return }

                        for (index, level) in audioLevels.enumerated() {
                            let xPosition = CGFloat(index) * totalBarWidth

                            // Convert decibel level (-160 to 0) to normalized value (0 to 1)
                            let normalizedLevel = normalizeAudioLevel(level)

                            // Calculate bar height based on normalized level
                            let barHeight = minBarHeight + (maxBarHeight - minBarHeight) * CGFloat(normalizedLevel)

                            // Calculate opacity fade for older samples (left to right)
                            let opacity = 0.3 + (Double(index) / Double(audioLevels.count)) * 0.7

                            // Draw symmetric bar (expanding from center)
                            let rect = CGRect(
                                x: xPosition,
                                y: centerY - barHeight / 2,
                                width: barWidth,
                                height: barHeight
                            )

                            let roundedRect = RoundedRectangle(cornerRadius: barWidth / 2)
                                .path(in: rect)

                            context.fill(
                                roundedRect,
                                with: .color(Color.primary.opacity(opacity))
                            )
                        }
                    }
                    .onAppear {
                        // Initialize audio levels array based on available width
                        let totalBarWidth = barWidth + barSpacing
                        let availableWidth = geometry.size.width
                        let barCount = Int(availableWidth / totalBarWidth)

                        if audioLevels.isEmpty || audioLevels.count != barCount {
                            audioLevels = Array(repeating: -160, count: barCount)
                        }
                    }
                    .onChange(of: geometry.size) { _, newSize in
                        // Handle size changes (e.g., rotation)
                        let totalBarWidth = barWidth + barSpacing
                        let availableWidth = newSize.width
                        let barCount = Int(availableWidth / totalBarWidth)

                        if audioLevels.count != barCount, barCount > 0 {
                            audioLevels = Array(repeating: -160, count: barCount)
                        }
                    }
                }
                .frame(height: maxBarHeight)
            }
            .padding(.horizontal, 0) // Match the input field padding
            .padding(.top, 0)
            .transition(.move(edge: .top).combined(with: .opacity))
            .onReceive(audioService.$audioLevel) { newLevel in
                // Only update waveform when actively recording
                guard recordingPhase == .recording, audioService.state == .recording else { return }

                // Update without animation for smooth performance
                if !audioLevels.isEmpty {
                    // Shift existing levels to the left
                    audioLevels.removeFirst()
                    // Add new level at the end
                    audioLevels.append(newLevel)
                }
            }
            .onChange(of: recordingPhase) { _, newPhase in
                switch newPhase {
                case .recording:
                    // Recording started - waveform will update via onReceive
                    break
                case .idle:
                    // Reset to baseline when idle
                    withAnimation(.easeOut(duration: 0.3)) {
                        audioLevels = Array(repeating: -160, count: audioLevels.count)
                    }
                case .preparingStart, .finishingEnd:
                    // Keep current state during transitions
                    break
                }
            }
        }

        private func normalizeAudioLevel(_ level: Float) -> Float {
            // Audio level is in decibels: -160 (silence) to 0 (max)
            // Convert to 0...1 range
            let clampedLevel = max(-60, min(0, level)) // Clamp to reasonable range
            let normalized = (clampedLevel + 60) / 60.0 // Convert to 0...1

            // Apply exponential curve for more natural visualization
            return pow(normalized, 2.0)
        }
    }

    // Preview support
    struct QuickNoteWaveformView_Previews: PreviewProvider {
        static var previews: some View {
            VStack(spacing: 20) {
                // Preparing state
                QuickNoteWaveformView(recordingPhase: .preparingStart)
                    .background(Color(.systemGray6))
                    .cornerRadius(12)

                // Recording state
                QuickNoteWaveformView(recordingPhase: .recording)
                    .background(Color(.systemGray6))
                    .cornerRadius(12)

                // Finishing state
                QuickNoteWaveformView(recordingPhase: .finishingEnd)
                    .background(Color(.systemGray6))
                    .cornerRadius(12)

                // Idle state
                QuickNoteWaveformView(recordingPhase: .idle)
                    .background(Color(.systemGray6))
                    .cornerRadius(12)
            }
            .padding()
            .previewLayout(.sizeThatFits)
        }
    }
#endif
