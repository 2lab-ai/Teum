import SafariServices
import SwiftUI

struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context _: Context) -> SFSafariViewController {
        let configuration = SFSafariViewController.Configuration()
        configuration.entersReaderIfAvailable = false
        configuration.barCollapsingEnabled = true

        let controller = SFSafariViewController(url: url, configuration: configuration)
        // Use default tint color for now
        return controller
    }

    func updateUIViewController(_: SFSafariViewController, context _: Context) {
        // No updates needed
    }
}

// Link detection helper
extension String {
    var detectedURLs: [NSRange] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }

        let matches = detector.matches(in: self, options: [], range: NSRange(location: 0, length: utf16.count))
        return matches.map(\.range)
    }

    func url(at range: NSRange) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }

        let matches = detector.matches(in: self, options: [], range: NSRange(location: 0, length: utf16.count))

        for match in matches {
            if match.range == range,
               let url = match.url
            {
                return url
            }
        }

        return nil
    }
}
