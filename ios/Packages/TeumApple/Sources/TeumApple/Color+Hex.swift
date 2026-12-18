import SwiftUI
import TeumCore
#if canImport(UIKit)
    import UIKit
#endif

public extension Color {
    /// `RRGGBB` or `#RRGGBB` — fixed palette colors written in code. Anything else reads as black.
    init(hex: String) {
        var value: UInt64 = 0
        Scanner(string: hex.hasPrefix("#") ? String(hex.dropFirst()) : hex).scanHexInt64(&value)
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    /// A stored color, such as a D-Day's.
    init(_ color: HexColor) {
        self.init(red: color.red, green: color.green, blue: color.blue)
    }
}

#if canImport(UIKit)
    public extension HexColor {
        /// The color as it is stored: sRGB, opacity dropped.
        init(_ color: Color) {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            self.init(red: Double(red), green: Double(green), blue: Double(blue))
        }
    }
#endif
