import SwiftUI

public enum ColorChoice: String, CaseIterable, Identifiable {
    case none
    case gray
    case paleRed
    case custom

    public var id: String { rawValue }

    // For backward compatibility with old SettingsView
    public func displayName() -> String {
        switch self {
        case .none: NSLocalizedString("color_none", comment: "")
        case .gray: NSLocalizedString("color_gray", comment: "")
        case .paleRed: NSLocalizedString("color_pale_red", comment: "")
        case .custom: NSLocalizedString("color_custom", comment: "")
        }
    }

    public var color: Color {
        switch self {
        case .none: .clear
        case .gray: .gray.opacity(0.2)
        case .paleRed: .red.opacity(0.2)
        case .custom: Color.accentColor.opacity(0.2)
        }
    }
}
