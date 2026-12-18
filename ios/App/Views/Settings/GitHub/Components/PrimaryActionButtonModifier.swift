import SwiftUI

extension View {
    /// Full-width primary action button chrome shared across GitHub sync flows:
    /// max-width frame, padding, dynamic background, white text, 12pt corners.
    /// Site-specific effects (shadow, symbolEffect, …) stay at the call site.
    func primaryActionButton(background: some View) -> some View {
        frame(maxWidth: .infinity)
            .padding()
            .background(background)
            .foregroundColor(.white)
            .cornerRadius(12)
    }
}
