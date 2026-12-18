import SwiftUI

enum DS {
    enum Duration {
        static let toastTransition: Double = 0.3
    }

    enum Layout {
        static let overlaySpacing: CGFloat = 8
    }

    enum Toast {
        // Simple (message-only) toast
        static let simpleCornerRadius: CGFloat = 8
        static let simpleBackground: Color = .black.opacity(0.8)
        static let simpleBottomOffset: CGFloat = 50
        static let simpleFontSize: CGFloat = 14
        static let simpleVerticalPadding: CGFloat = 10

        // Action (message + button) toast
        static let actionCornerRadius: CGFloat = 12
        static let actionBackground: Color = .black.opacity(0.9)
        static let actionBottomOffset: CGFloat = 20
        static let actionFontSize: CGFloat = 15
        static let actionVerticalPadding: CGFloat = 16

        // Shared
        static let horizontalPadding: CGFloat = 16
    }
}
