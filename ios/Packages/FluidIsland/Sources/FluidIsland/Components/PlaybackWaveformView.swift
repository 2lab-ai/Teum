import SwiftUI

public struct PlaybackWaveformView: View {
    public var levelProvider: () -> [CGFloat]
    public var barWidth: CGFloat
    public var barSpacing: CGFloat
    public var maxBarHeight: CGFloat
    public var minBarHeight: CGFloat
    public var color: Color

    public init(
        levelProvider: @escaping () -> [CGFloat],
        barWidth: CGFloat = 3,
        barSpacing: CGFloat = 2,
        maxBarHeight: CGFloat = 30,
        minBarHeight: CGFloat = 2,
        color: Color = .primary
    ) {
        self.levelProvider = levelProvider
        self.barWidth = barWidth
        self.barSpacing = barSpacing
        self.maxBarHeight = maxBarHeight
        self.minBarHeight = minBarHeight
        self.color = color
    }

    public var body: some View {
        GeometryReader { geometry in
            let totalBarWidth = barWidth + barSpacing
            let barCount = Int(geometry.size.width / totalBarWidth)
            let levels = Array(levelProvider().suffix(barCount))
            let centerY = geometry.size.height / 2

            Canvas { ctx, _ in
                guard !levels.isEmpty else { return }
                for (idx, level) in levels.enumerated() {
                    let x = CGFloat(idx) * totalBarWidth
                    let normalized = max(0.0, min(1.0, level))
                    let h = minBarHeight + (maxBarHeight - minBarHeight) * normalized
                    let rect = CGRect(x: x, y: centerY - h / 2, width: barWidth, height: h)
                    let path = RoundedRectangle(cornerRadius: barWidth / 2).path(in: rect)
                    let opacity = 0.35 + (Double(idx) / Double(levels.count)) * 0.65
                    ctx.fill(path, with: .color(color.opacity(opacity)))
                }
            }
        }
        .frame(height: maxBarHeight)
        .accessibilityHidden(true)
    }
}
