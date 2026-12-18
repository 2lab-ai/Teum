import SwiftUI

public struct IslandHeader<Leading: View, Title: View, Trailing: View>: View {
    private let theme: FluidIslandTheme
    private let leading: Leading
    private let title: Title
    private let trailing: Trailing

    public init(
        theme: FluidIslandTheme,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder title: () -> Title,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.theme = theme
        self.leading = leading()
        self.title = title()
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(spacing: FluidIslandMetrics.headerSpacing) {
            leading
            title
            Spacer(minLength: 0)
            trailing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

public struct IslandIconBadge: View {
    public var systemName: String
    public var theme: FluidIslandTheme
    public var size: CGFloat = FluidIslandMetrics.headerIconSize

    public init(systemName: String, theme: FluidIslandTheme, size: CGFloat = FluidIslandMetrics.headerIconSize) {
        self.systemName = systemName
        self.theme = theme
        self.size = size
    }

    public var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.54, weight: .semibold))
            .foregroundStyle(theme.foreground)
            .frame(width: size, height: size)
            .background(Circle().fill(theme.backgroundTint))
    }
}

public struct IslandCloseButton: View {
    public var action: () -> Void
    public init(action: @escaping () -> Void) { self.action = action }

    public var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.red))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }
}
