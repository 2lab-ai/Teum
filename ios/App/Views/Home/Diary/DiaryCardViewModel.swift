import Foundation
import TeumApple
import SwiftUI

@MainActor
class DiaryCardViewModel: ObservableObject {
    @Published var linkPreviews: [URL: LinkPreview] = [:]
    @Published var loadingURLs: Set<URL> = []
    @Published var failedURLs: Set<URL> = []

    private var loadTasks: [URL: Task<Void, Never>] = [:]

    /// Fetches a preview for each link in `text` with `service` (the views' environment object).
    func loadPreviews(for text: String, using service: LinkPreviewService) {
        // Cancel existing tasks
        loadTasks.values.forEach { $0.cancel() }
        loadTasks.removeAll()

        // Extract URLs from text
        let urls = extractURLs(from: text)

        // Load previews for new URLs
        for url in urls {
            guard linkPreviews[url] == nil, !failedURLs.contains(url) else { continue }

            let task = Task {
                await loadPreview(for: url, using: service)
            }
            loadTasks[url] = task
        }
    }

    private func loadPreview(for url: URL, using service: LinkPreviewService) async {
        guard !Task.isCancelled else { return }

        loadingURLs.insert(url)
        defer { loadingURLs.remove(url) }

        do {
            let preview = try await service.fetchPreview(for: url)
            if !Task.isCancelled {
                linkPreviews[url] = preview
            }
        } catch {
            if !Task.isCancelled {
                failedURLs.insert(url)
            }
        }
    }

    private func extractURLs(from text: String) -> [URL] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }

        let matches = detector.matches(
            in: text,
            options: [],
            range: NSRange(location: 0, length: text.utf16.count)
        )

        return matches.compactMap { match in
            guard let url = match.url else { return nil }

            // Only include http/https URLs
            guard let scheme = url.scheme?.lowercased(),
                  ["http", "https"].contains(scheme)
            else {
                return nil
            }

            return url
        }
    }

    func cancelAllTasks() {
        loadTasks.values.forEach { $0.cancel() }
        loadTasks.removeAll()
    }
}
