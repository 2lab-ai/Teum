import SwiftUI

public struct FluidIslandStyle: Sendable {
    public var cornerRadius: CGFloat
    public var horizontalPadding: CGFloat
    public var verticalPaddingCollapsed: CGFloat
    public var verticalPaddingExpanded: CGFloat
    public var collapsedSize: CGSize
    public var background: Background
    public var shadow: Shadow

    public struct Background: Sendable {
        public var material: Material
        public var tint: Color
        public init(material: Material = .ultraThinMaterial, tint: Color = Color.black.opacity(0.85)) {
            self.material = material
            self.tint = tint
        }
    }

    public struct Shadow: Sendable {
        public var color: Color
        public var radius: CGFloat
        public var y: CGFloat
        public init(color: Color = Color.black.opacity(0.25), radius: CGFloat = 18, y: CGFloat = 10) {
            self.color = color
            self.radius = radius
            self.y = y
        }
    }

    public init(
        cornerRadius: CGFloat = 20,
        horizontalPadding: CGFloat = 16,
        verticalPaddingCollapsed: CGFloat = 6,
        verticalPaddingExpanded: CGFloat = 12,
        collapsedSize: CGSize = CGSize(width: 126, height: 37),
        background: Background = Background(),
        shadow: Shadow = Shadow()
    ) {
        self.cornerRadius = cornerRadius
        self.horizontalPadding = horizontalPadding
        self.verticalPaddingCollapsed = verticalPaddingCollapsed
        self.verticalPaddingExpanded = verticalPaddingExpanded
        self.collapsedSize = collapsedSize
        self.background = background
        self.shadow = shadow
    }
}

public enum FluidIslandPhase: Equatable {
    case collapsed
    case expandingWidth
    case expanded
}

public enum FluidIslandTheme: Sendable, Equatable {
    case neutral
    case info
    case success
    case warning
    case danger

    public var foreground: Color {
        switch self {
        case .neutral: Color.primary
        case .info: .blue
        case .success: .green
        case .warning: .orange
        case .danger: .red
        }
    }

    public var backgroundTint: Color {
        switch self {
        case .neutral: Color.gray.opacity(0.15)
        case .info: Color.blue.opacity(0.15)
        case .success: Color.green.opacity(0.15)
        case .warning: Color.orange.opacity(0.15)
        case .danger: Color.red.opacity(0.15)
        }
    }
}

public enum FluidIslandMetrics {
    public static let headerIconSize: CGFloat = 26
    public static let headerSpacing: CGFloat = 12
    public static let headerTitleFont: Font = .system(size: 14, weight: .semibold)
    public static let headerSubtitleFont: Font = .system(size: 12)
    public static let pillTimerFont: Font = .caption
    public static let actionCornerRadius: CGFloat = 14
}
