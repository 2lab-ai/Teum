#if !EXTENSION
    import SwiftUI

    struct AudioWaveformView: View {
        let audioLevel: Float // -160 to 0 dB
        let duration: TimeInterval
        @State private var waveformData: [CGFloat] = []

        private let maxDataPoints = 90 // 30 seconds * 3 points per second
        private let updateInterval: TimeInterval = 0.33 // ~3 updates per second
        @State private var lastUpdateTime = Date()

        var body: some View {
            GeometryReader { _ in
                ZStack {
                    // Background
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.black.opacity(0.05))

                    // Waveform
                    Canvas { context, size in
                        let width = size.width
                        let height = size.height
                        let barWidth = width / CGFloat(maxDataPoints)
                        let centerY = height / 2

                        // Draw waveform bars
                        for (index, amplitude) in waveformData.enumerated() {
                            let xPosition = CGFloat(index) * barWidth
                            let barHeight = amplitude * height * 0.8 // 80% of height max

                            // Calculate opacity based on position (fade older samples)
                            let opacity = Double(index) / Double(max(waveformData.count, 1))

                            // Draw bar
                            let rect = CGRect(
                                x: xPosition,
                                y: centerY - barHeight / 2,
                                width: max(1, barWidth - 1),
                                height: barHeight
                            )

                            context.fill(
                                Path(roundedRect: rect, cornerRadius: barWidth / 2),
                                with: .color(.primary.opacity(opacity * 0.8))
                            )
                        }

                        // Draw 30-second markers
                        let segmentWidth = width / 2 // Two 30-second segments visible
                        for segmentIndex in 0 ..< 3 {
                            let xPosition = CGFloat(segmentIndex) * segmentWidth
                            if xPosition > 0, xPosition < width {
                                context.stroke(
                                    Path { path in
                                        path.move(to: CGPoint(x: xPosition, y: 0))
                                        path.addLine(to: CGPoint(x: xPosition, y: height))
                                    },
                                    with: .color(.gray.opacity(0.3)),
                                    lineWidth: 1
                                )
                            }
                        }
                    }

                    // Time markers
                    HStack {
                        Text("0s")
                            .font(.system(size: 10))
                            .foregroundColor(.gray)

                        Spacer()

                        if duration > 30 {
                            Text("30s")
                                .font(.system(size: 10))
                                .foregroundColor(.gray)
                        }

                        Spacer()

                        Text("\(Int(min(duration, 60)))s")
                            .font(.system(size: 10))
                            .foregroundColor(.gray)
                    }
                    .padding(.horizontal, 4)
                    .padding(.bottom, 2)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .frame(height: 60)
            .onChange(of: audioLevel) { _, newLevel in
                updateWaveform(with: newLevel)
            }
            .onChange(of: duration) { _, _ in
                // Reset waveform every 30 seconds
                if Int(duration).isMultiple(of: 30), duration > 0 {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        waveformData.removeAll()
                    }
                }
            }
        }

        private func updateWaveform(with level: Float) {
            let now = Date()
            guard now.timeIntervalSince(lastUpdateTime) >= updateInterval else { return }
            lastUpdateTime = now

            // Convert dB to normalized amplitude (0-1)
            // -160 dB = silence (0), 0 dB = max (1)
            let normalizedLevel = max(0, (level + 160) / 160)

            // Apply logarithmic scaling for better visual representation
            let visualAmplitude = pow(normalizedLevel, 0.5) // Square root for more responsive visuals

            withAnimation(.linear(duration: updateInterval)) {
                waveformData.append(CGFloat(visualAmplitude))

                // Keep only the last maxDataPoints
                if waveformData.count > maxDataPoints {
                    waveformData.removeFirst()
                }
            }
        }
    }

    struct AudioLevelIndicator: View {
        let audioLevel: Float // -160 to 0 dB
        @State private var levels: [CGFloat] = Array(repeating: 0, count: 5)

        var body: some View {
            HStack(spacing: 2) {
                ForEach(0 ..< 5) { index in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(levelColor(for: index))
                        .frame(width: 4, height: CGFloat(8 + index * 3))
                        .opacity(isActive(index: index) ? 1 : 0.3)
                        .animation(.easeOut(duration: 0.1), value: audioLevel)
                }
            }
            .frame(height: 20)
        }

        private func isActive(index: Int) -> Bool {
            let normalizedLevel = max(0, (audioLevel + 160) / 160)
            let threshold = CGFloat(index) / 5.0
            return CGFloat(normalizedLevel) > threshold
        }

        private func levelColor(for index: Int) -> Color {
            switch index {
            case 0, 1: .primary.opacity(0.55)
            case 2, 3: .primary.opacity(0.8)
            case 4: .primary
            default: .gray
            }
        }
    }

    #Preview {
        VStack(spacing: 20) {
            AudioWaveformView(audioLevel: -40, duration: 15)
                .padding()

            AudioLevelIndicator(audioLevel: -40)
                .padding()
        }
    }
#endif
