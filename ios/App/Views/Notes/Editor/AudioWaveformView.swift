#if !EXTENSION
    import SwiftUI

    /// A short trailing history of measured dBFS samples from the active take.
    struct AudioWaveformView: View {
        let samples: [Float]
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let reduced = reduceMotion
            Canvas { context, size in
                let count = max(1, Int(size.width / 4))
                let gap = size.width / CGFloat(count)
                let empty = max(0, count - samples.count)
                for index in 0..<count {
                    let db: Float
                    if reduced {
                        // Keep the position fixed, showing only current input.
                        let threshold = Float(index + 1) / Float(count) * 55 - 60
                        db = (samples.last ?? -160) >= threshold ? -10 : -160
                    } else {
                        db = index < empty ? -160 : samples[samples.count - count + index]
                    }
                    let level = CGFloat(min(1, max(0, (db + 60) / 55)))
                    let height = 1.5 + (size.height - 1.5) * level * level
                    let rect = CGRect(x: (CGFloat(index) + 0.5) * gap - 1, y: (size.height - height) / 2,
                                      width: 2, height: height)
                    let opacity = 0.42 + 0.58 * Double(index + 1) / Double(count)
                    context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(.primary.opacity(opacity)))
                }
            }
            .frame(height: 28)
        }
    }
#endif
