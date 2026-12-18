import SwiftUI

public struct FluidIslandContext {
    public let theme: FluidIslandTheme
}

public struct FluidIslandContainer<Header: View, Content: View>: View {
    private let style: FluidIslandStyle
    private let theme: FluidIslandTheme
    private let header: () -> Header
    private let content: () -> Content

    @State private var phase: FluidIslandPhase = .collapsed
    @State private var containerWidth: CGFloat
    @State private var containerHeight: CGFloat
    @State private var measuredContentHeight: CGFloat = 0

    public init(
        style: FluidIslandStyle = FluidIslandStyle(),
        theme: FluidIslandTheme = .neutral,
        @ViewBuilder header: @escaping () -> Header,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.style = style
        self.theme = theme
        self.header = header
        self.content = content
        _containerWidth = State(initialValue: style.collapsedSize.width)
        _containerHeight = State(initialValue: style.collapsedSize.height)
    }

    public var body: some View {
        GeometryReader { proxy in
            let fullWidth = proxy.size.width - style.horizontalPadding * 2

            ZStack(alignment: .top) {
                VStack(spacing: 0) {
                    header()
                        .padding(.horizontal, style.horizontalPadding - 2)
                        .padding(.vertical, currentVerticalPadding)
                    if phase == .expanded {
                        VStack(spacing: 12) {
                            content()
                                .background(HeightReader(height: $measuredContentHeight))
                        }
                        .padding(.horizontal, style.horizontalPadding)
                        .padding(.bottom, style.verticalPaddingExpanded)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .frame(width: containerWidth, height: containerHeight, alignment: .top)
                .background(
                    RoundedRectangle(cornerRadius: style.cornerRadius, style: .continuous)
                        .fill(style.background.tint)
                        .background(style.background.material, in: RoundedRectangle(cornerRadius: style.cornerRadius, style: .continuous))
                        .shadow(color: style.shadow.color, radius: style.shadow.radius, y: style.shadow.y)
                )
                .padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: .top)
                .onAppear {
                    // Phase 1: width expansion
                    withAnimation(.interpolatingSpring(stiffness: 220, damping: 22).speed(1.0)) {
                        phase = .expandingWidth
                        containerWidth = fullWidth
                        containerHeight = style.collapsedSize.height
                    }
                    // Phase 2: height expansion after slight delay
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        withAnimation(.interpolatingSpring(stiffness: 220, damping: 24)) {
                            phase = .expanded
                            let targetHeight = style.verticalPaddingExpanded + measuredContentHeight + style.verticalPaddingExpanded + currentHeaderHeight
                            containerHeight = max(style.collapsedSize.height, min(targetHeight, 1000))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .onChange(of: measuredContentHeight) { new in
                if phase == .expanded {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
                        let targetHeight = style.verticalPaddingExpanded + new + style.verticalPaddingExpanded + currentHeaderHeight
                        containerHeight = max(style.collapsedSize.height, min(targetHeight, 1000))
                    }
                }
            }
        }
    }

    private var currentHeaderHeight: CGFloat {
        // Approximate collapsed header height equals collapsed size height
        style.collapsedSize.height
    }

    private var currentVerticalPadding: CGFloat {
        switch phase {
        case .collapsed, .expandingWidth:
            style.verticalPaddingCollapsed
        case .expanded:
            style.verticalPaddingExpanded
        }
    }
}

// MARK: - Helpers

private struct HeightReader: View {
    @Binding var height: CGFloat
    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .preference(key: HeightPreferenceKey.self, value: proxy.size.height)
        }
        .onPreferenceChange(HeightPreferenceKey.self) { height = $0 }
    }
}

private struct HeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
