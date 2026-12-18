import TeumApple
import SwiftUI

struct LinkPreviewView: View {
    let preview: LinkPreview
    let onTap: () -> Void

    @State private var imageData: Data?
    @State private var isLoadingImage = false
    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                // Image thumbnail
                if let imageURL = preview.imageURL {
                    AsyncImage(url: imageURL) { phase in
                        switch phase {
                        case .empty: ProgressView()
                            .frame(width: 60, height: 60)
                        case let .success(image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 128, height: 128)
                                .clipped()
                                .cornerRadius(8)
                        case .failure: Image(systemName: "photo")
                            .foregroundColor(.secondary)
                            .frame(width: 60, height: 60)
                            .background(Color.secondary.opacity(0.1))
                            .cornerRadius(8)
                        @unknown default: EmptyView()
                        }
                    }
                } else {
                    // Fallback icon based on type
                    Image(systemName: iconForType(preview.type))
                        .font(.title2)
                        .foregroundColor(.secondary)
                        .frame(width: 60, height: 60)
                        .background(Color.secondary.opacity(0.1))
                        .cornerRadius(8)
                }

                // Text content
                VStack(alignment: .leading, spacing: 4) {
                    if let title = preview.title {
                        Text(title)
                            .font(.headline)
                            .foregroundColor(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }

                    if let description = preview.description {
                        Text(description)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }

                    HStack {
                        if let siteName = preview.siteName {
                            Text(siteName)
                                .font(.caption2)
                                .foregroundColor(themeManager.accentColor)
                        }

                        Spacer()

                        Image(systemName: "arrow.up.right.square")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(6)
            .background(Color(UIColor.secondarySystemBackground))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
            )
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func iconForType(_ type: LinkPreviewType) -> String {
        switch type {
        case .website:
            "globe"
        case .image:
            "photo"
        case .video:
            "play.rectangle"
        case .article:
            "doc.text"
        case .twitter:
            "bubble.left"
        case .youtube:
            "play.rectangle.fill"
        }
    }
}

// MARK: - Loading View

struct LinkPreviewLoadingView: View {
    @State private var isAnimating = false

    var body: some View {
        HStack(spacing: 12) {
            // Placeholder image
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.2))
                .frame(width: 60, height: 60)
                .overlay(
                    ProgressView()
                        .scaleEffect(0.6)
                )

            VStack(alignment: .leading, spacing: 8) {
                // Title placeholder
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.secondary.opacity(0.2))
                    .frame(height: 16)
                    .frame(maxWidth: .infinity)

                // Description placeholder
                VStack(alignment: .leading, spacing: 4) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.secondary.opacity(0.15))
                        .frame(height: 12)

                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.secondary.opacity(0.15))
                        .frame(height: 12)
                        .frame(maxWidth: 200)
                }

                // URL placeholder
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.secondary.opacity(0.1))
                    .frame(width: 100, height: 10)
            }

            Spacer(minLength: 0)
        }
        .padding()
        .background(Color(UIColor.secondarySystemBackground))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
        )
        .opacity(isAnimating ? 0.6 : 1.0)
        .animation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true), value: isAnimating)
        .onAppear {
            isAnimating = true
        }
    }
}

// MARK: - Compact Preview

struct LinkPreviewCompactView: View {
    let preview: LinkPreview
    let onTap: () -> Void

    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Image(systemName: iconForType(preview.type))
                    .font(.caption)
                    .foregroundColor(themeManager.accentColor)

                Text(preview.title ?? preview.siteName ?? "Link")
                    .font(.caption)
                    .foregroundColor(themeManager.accentColor)
                    .lineLimit(1)

                Image(systemName: "arrow.up.right.square")
                    .font(.caption2)
                    .foregroundColor(themeManager.accentColor.opacity(0.6))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(themeManager.accentColor.opacity(0.1))
            .cornerRadius(16)
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func iconForType(_ type: LinkPreviewType) -> String {
        switch type {
        case .website:
            "globe"
        case .image:
            "photo"
        case .video:
            "play.rectangle"
        case .article:
            "doc.text"
        case .twitter:
            "bubble.left"
        case .youtube:
            "play.rectangle.fill"
        }
    }
}

// MARK: - Preview Provider

#Preview("Link Preview") {
    VStack(spacing: 20) {
        LinkPreviewView(
            preview: LinkPreview(
                url: URL(string: "https://example.com")!,
                title: "Example Website",
                description: "This is a sample description for the preview. It can be multiple lines long.",
                imageURL: URL(string: "https://via.placeholder.com/150")!,
                siteName: "example.com",
                type: .website,
                fetchedAt: Date()
            )
        ) {}

        LinkPreviewLoadingView()

        LinkPreviewCompactView(
            preview: LinkPreview(
                url: URL(string: "https://example.com")!,
                title: "Example Article",
                description: nil,
                imageURL: nil,
                siteName: "example.com",
                type: .article,
                fetchedAt: Date()
            )
        ) {}
    }
    .padding()
    .environmentObject(ThemeManager())
}

#Preview("Link Preview Types") {
    VStack(spacing: 16) {
        ForEach([LinkPreviewType.website, .article, .video, .youtube, .twitter, .image], id: \.self) { type in
            LinkPreviewView(
                preview: LinkPreview(
                    url: URL(string: "https://example.com")!,
                    title: "\(type.rawValue.capitalized) Preview",
                    description: "This is a \(type.rawValue) type preview",
                    imageURL: nil,
                    siteName: "example.com",
                    type: type,
                    fetchedAt: Date()
                )
            ) {}
        }
    }
    .padding()
    .environmentObject(ThemeManager())
}
