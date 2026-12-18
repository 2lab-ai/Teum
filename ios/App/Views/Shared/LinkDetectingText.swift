import TeumApple
import SwiftUI

struct LinkDetectingText: View {
    let text: String
    let font: Font
    let color: Color
    @State private var safariURL: IdentifiableURL?
    @EnvironmentObject var themeManager: ThemeManager

    // Cache NSDataDetector as static property for performance
    private static let urlDetector: NSDataDetector? = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue
    )

    var body: some View {
        Text(createAttributedString())
            .font(font)
            .foregroundColor(color)
            .environment(\.openURL, OpenURLAction { url in
                // Validate URL before opening
                if isValidURL(url) {
                    safariURL = IdentifiableURL(url: url)
                    return .handled
                }
                return .discarded
            })
            .sheet(item: $safariURL) { identifiableURL in
                SafariView(url: identifiableURL.url)
            }
    }

    private func createAttributedString() -> AttributedString {
        var attributed = AttributedString(text)

        // Use cached detector
        guard let detector = Self.urlDetector else { return attributed }

        let matches = detector.matches(
            in: text,
            options: [],
            range: NSRange(location: 0, length: text.utf16.count)
        )

        for match in matches {
            if let range = Range(match.range, in: text),
               let url = match.url,
               isValidURL(url), // Validate URL
               let attributedRange = Range(range, in: attributed)
            {
                attributed[attributedRange].link = url
                attributed[attributedRange].foregroundColor = themeManager.accentColor
                attributed[attributedRange].underlineStyle = .single
            }
        }

        return attributed
    }

    // Add URL validation for security
    private func isValidURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        let allowedSchemes = ["http", "https", "mailto", "tel", "teum"]
        return allowedSchemes.contains(scheme)
    }
}

// Extract common logic to avoid duplication
extension String {
    private static let urlDetector: NSDataDetector? = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue
    )

    func attributedStringWithLinks(accentColor: Color) -> AttributedString {
        var attributed = AttributedString(self)

        guard let detector = Self.urlDetector else { return attributed }

        let matches = detector.matches(
            in: self,
            options: [],
            range: NSRange(location: 0, length: utf16.count)
        )

        for match in matches {
            if let range = Range(match.range, in: self),
               let url = match.url,
               let attributedRange = Range(range, in: attributed)
            {
                // Validate URL
                guard let scheme = url.scheme?.lowercased() else { continue }
                let allowedSchemes = ["http", "https", "mailto", "tel", "teum"]
                guard allowedSchemes.contains(scheme) else { continue }

                attributed[attributedRange].foregroundColor = accentColor
                attributed[attributedRange].underlineStyle = .single
            }
        }

        return attributed
    }
}

// Wrapper for URL to make it Identifiable
struct IdentifiableURL: Identifiable {
    let id = UUID()
    let url: URL
}
