import Foundation
import SwiftUI

// MARK: - Link Preview Models

public struct LinkPreview: Codable, Equatable {
    public let url: URL
    public let title: String?
    public let description: String?
    public let imageURL: URL?
    public let siteName: String?
    public let type: LinkPreviewType
    public let fetchedAt: Date

    public init(
        url: URL,
        title: String?,
        description: String? = nil,
        imageURL: URL? = nil,
        siteName: String? = nil,
        type: LinkPreviewType,
        fetchedAt: Date
    ) {
        self.url = url
        self.title = title
        self.description = description
        self.imageURL = imageURL
        self.siteName = siteName
        self.type = type
        self.fetchedAt = fetchedAt
    }

    public var isValid: Bool {
        title != nil || description != nil || imageURL != nil
    }
}

public enum LinkPreviewType: String, Codable {
    case website
    case image
    case video
    case article
    case twitter
    case youtube
}

public enum LinkPreviewError: LocalizedError {
    case invalidURL
    case networkError(Error)
    case parseError
    case timeout
    case unsupportedContentType
    case tooManyRedirects

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            "Invalid URL"
        case let .networkError(error):
            "Network error: \(error.localizedDescription)"
        case .parseError:
            "Failed to parse preview data"
        case .timeout:
            "Request timed out"
        case .unsupportedContentType:
            "Unsupported content type"
        case .tooManyRedirects:
            "Too many redirects"
        }
    }
}

// MARK: - Link Preview Service

@MainActor
public class LinkPreviewService: ObservableObject {
    // MARK: - Properties

    @Published public var isFetching = false
    @Published public var activeFetches: Set<URL> = []

    private let cache: CacheManager<URL, LinkPreview>
    private let session: URLSession
    private let maxConcurrentFetches = 3
    private let fetchTimeout: TimeInterval = 5.0
    private let maxRedirects = 3

    private var currentFetches: [URL: Task<LinkPreview, Error>] = [:]

    // MARK: - Initialization

    public init(
        cache: CacheManager<URL, LinkPreview>? = nil,
        session: URLSession? = nil
    ) {
        // Configure cache
        if let providedCache = cache {
            self.cache = providedCache
        } else {
            let cacheConfig = LinkPreviewCacheConfiguration()
            self.cache = CacheManager(configuration: cacheConfig)
        }

        // Configure URLSession
        if let providedSession = session {
            self.session = providedSession
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = fetchTimeout
            config.timeoutIntervalForResource = fetchTimeout
            config.waitsForConnectivity = false
            config.httpMaximumConnectionsPerHost = 2
            self.session = URLSession(configuration: config)
        }
    }

    // MARK: - Public Methods

    public func fetchPreview(for url: URL) async throws -> LinkPreview {
        // Check cache first
        if let cached = await cache.get(for: url) {
            return cached
        }

        // Check if already fetching
        if let existingTask = currentFetches[url] {
            return try await existingTask.value
        }

        // Start new fetch
        let task = Task {
            activeFetches.insert(url)
            defer {
                activeFetches.remove(url)
                currentFetches.removeValue(forKey: url)
            }

            do {
                let preview = try await performFetch(url: url)
                await cache.set(preview, for: url)
                return preview
            } catch {
                throw error
            }
        }

        currentFetches[url] = task
        return try await task.value
    }

    public func prefetchPreviews(for urls: [URL]) async {
        // Limit concurrent fetches
        let urlsToFetch = Array(urls.prefix(maxConcurrentFetches))

        await withTaskGroup(of: Void.self) { group in
            for url in urlsToFetch {
                group.addTask {
                    _ = try? await self.fetchPreview(for: url)
                }
            }
        }
    }

    public func clearCache() async {
        await cache.removeAll()
    }

    // MARK: - Private Methods

    private func performFetch(url: URL, redirectCount: Int = 0) async throws -> LinkPreview {
        guard redirectCount < maxRedirects else {
            throw LinkPreviewError.tooManyRedirects
        }

        // Determine content type from URL first
        if isImageURL(url) {
            return createImagePreview(from: url)
        }

        // Special handling for known sites
        if let specialPreview = try await fetchSpecialPreview(for: url) {
            return specialPreview
        }

        // Fetch HTML content
        var request = URLRequest(url: url)
        let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) " +
            "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)

        // Handle redirects
        if let httpResponse = response as? HTTPURLResponse,
           (300 ... 399).contains(httpResponse.statusCode),
           let location = httpResponse.value(forHTTPHeaderField: "Location"),
           let redirectURL = URL(string: location, relativeTo: url)
        {
            return try await performFetch(url: redirectURL, redirectCount: redirectCount + 1)
        }

        // Check content type
        if let mimeType = response.mimeType {
            if mimeType.hasPrefix("image/") {
                return createImagePreview(from: url)
            } else if !mimeType.contains("html") {
                throw LinkPreviewError.unsupportedContentType
            }
        }

        // Parse HTML
        guard let html = String(data: data, encoding: .utf8) else {
            throw LinkPreviewError.parseError
        }

        return try parseHTMLPreview(from: html, url: url)
    }

    private func parseHTMLPreview(from html: String, url: URL) throws -> LinkPreview {
        var title: String?
        var description: String?
        var imageURL: URL?
        var siteName: String?

        // Simple regex-based parsing for OpenGraph tags
        // In production, consider using a proper HTML parser

        // Extract OpenGraph tags
        title = extractMetaContent(from: html, property: "og:title")
            ?? extractMetaContent(from: html, name: "twitter:title")
            ?? extractTitleTag(from: html)

        description = extractMetaContent(from: html, property: "og:description")
            ?? extractMetaContent(from: html, name: "twitter:description")
            ?? extractMetaContent(from: html, name: "description")

        if let imageURLString = extractMetaContent(from: html, property: "og:image")
            ?? extractMetaContent(from: html, name: "twitter:image")
        {
            imageURL = URL(string: imageURLString, relativeTo: url)
        }

        siteName = extractMetaContent(from: html, property: "og:site_name")
            ?? url.host

        // Determine type
        let type = determineType(from: url, html: html)

        return LinkPreview(
            url: url,
            title: title?.trimmingCharacters(in: .whitespacesAndNewlines),
            description: description?.trimmingCharacters(in: .whitespacesAndNewlines),
            imageURL: imageURL,
            siteName: siteName,
            type: type,
            fetchedAt: Date()
        )
    }

    private func extractMetaContent(from html: String, property: String? = nil, name: String? = nil) -> String? {
        let pattern: String
        if let property {
            pattern = #"<meta\s+property=["']?\#(property)["']?\s+content=["']([^"']+)["']"#
        } else if let name {
            pattern = #"<meta\s+name=["']?\#(name)["']?\s+content=["']([^"']+)["']"#
        } else {
            return nil
        }

        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return nil
        }

        let range = NSRange(html.startIndex..., in: html)
        guard let match = regex.firstMatch(in: html, options: [], range: range),
              match.numberOfRanges > 2,
              let contentRange = Range(match.range(at: 2), in: html)
        else {
            return nil
        }

        return String(html[contentRange])
    }

    private func extractTitleTag(from html: String) -> String? {
        let pattern = #"<title>([^<]+)</title>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return nil
        }

        let range = NSRange(html.startIndex..., in: html)
        guard let match = regex.firstMatch(in: html, options: [], range: range),
              match.numberOfRanges > 1,
              let titleRange = Range(match.range(at: 1), in: html)
        else {
            return nil
        }

        return String(html[titleRange])
    }

    private func determineType(from url: URL, html: String) -> LinkPreviewType {
        let urlString = url.absoluteString.lowercased()

        if urlString.contains("youtube.com") || urlString.contains("youtu.be") {
            return .youtube
        } else if urlString.contains("twitter.com") || urlString.contains("x.com") {
            return .twitter
        } else if extractMetaContent(from: html, property: "og:type")?.contains("article") == true {
            return .article
        } else if extractMetaContent(from: html, property: "og:type")?.contains("video") == true {
            return .video
        }

        return .website
    }

    private func isImageURL(_ url: URL) -> Bool {
        let imageExtensions = ["jpg", "jpeg", "png", "gif", "webp", "svg", "bmp", "ico"]
        let pathExtension = url.pathExtension.lowercased()
        return imageExtensions.contains(pathExtension)
    }

    private func createImagePreview(from url: URL) -> LinkPreview {
        LinkPreview(
            url: url,
            title: url.lastPathComponent,
            description: "Image",
            imageURL: url,
            siteName: url.host,
            type: .image,
            fetchedAt: Date()
        )
    }

    private func fetchSpecialPreview(for url: URL) async throws -> LinkPreview? {
        let urlString = url.absoluteString.lowercased()

        // YouTube special handling
        if urlString.contains("youtube.com/watch") || urlString.contains("youtu.be/") {
            return try await fetchYouTubePreview(url: url)
        }

        // Add more special handlers as needed

        return nil
    }

    private func fetchYouTubePreview(url: URL) async throws -> LinkPreview? {
        // Extract video ID
        var videoId: String?

        if url.host?.contains("youtube.com") == true {
            videoId = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?
                .first { $0.name == "v" }?
                .value
        } else if url.host?.contains("youtu.be") == true {
            videoId = url.pathComponents.last
        }

        guard let videoId else { return nil }

        // For now, return a simple preview
        // In production, you might want to use YouTube Data API
        return LinkPreview(
            url: url,
            title: "YouTube Video",
            description: "Watch on YouTube",
            imageURL: URL(string: "https://img.youtube.com/vi/\(videoId)/maxresdefault.jpg"),
            siteName: "YouTube",
            type: .youtube,
            fetchedAt: Date()
        )
    }
}

// MARK: - Cache Configuration

public struct LinkPreviewCacheConfiguration: CacheConfiguration {
    public let memoryCountLimit = 50
    public let memoryCostLimit = 20 * 1024 * 1024 // 20 MB
    public let diskCacheDirectory = "LinkPreviews"
    public let maxDiskSize = 50 * 1024 * 1024 // 50 MB
    public let expirationDays = 7

    public init() {}
}
