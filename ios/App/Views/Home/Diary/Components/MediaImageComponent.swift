import TeumCore
import SwiftUI

struct MediaImageComponent: View {
    let attachment: MediaAttachment
    let loadedImage: UIImage?
    let onTap: () -> Void

    var body: some View {
        Group {
            if let image = loadedImage {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: frameWidth, height: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .onTapGesture { onTap() }
            } else {
                // Loading placeholder
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.gray.opacity(0.2))
                    .frame(width: frameWidth, height: 200)
                    .overlay(
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle())
                    )
            }
        }
        // Fullscreen handling delegated to parent via onTap
    }

    private var frameWidth: CGFloat {
        // Calculate width based on aspect ratio and screen size
        let screenWidth = UIScreen.main.bounds.width
        let padding: CGFloat = 32 // Account for margins

        if let width = attachment.width, let height = attachment.height, height > 0 {
            let aspectRatio = CGFloat(width) / CGFloat(height)
            let calculatedWidth = 200 * aspectRatio // Height is fixed at 200
            // Limit maximum width to screen width minus padding
            return min(calculatedWidth, screenWidth - padding)
        }

        // Default width if no dimensions available
        return min(300, screenWidth - padding)
    }
}
