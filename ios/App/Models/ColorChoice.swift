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
        case .none: "None"
        case .gray: "Gray"
        case .paleRed: "Pale Red"
        case .custom: "Custom"
        }
    }

    // SwiftUI-friendly computed property
    public var localizedDisplayName: LocalizedStringKey {
        LocalizedStringKey(displayName())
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
