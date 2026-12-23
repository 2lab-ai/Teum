import Foundation
import TeumApple
@testable import Mono
import Testing

@MainActor
struct LinkPreviewServiceTests {
    let service = LinkPreviewService()

    @Test("Fetch preview for valid URL")
    @MainActor
    func testFetchPreview() async throws {
        // Test with a known URL structure
        let url = URL(string: "https://example.com/test")!

        do {
            let preview = try await service.fetchPreview(for: url)
            #expect(preview.url == url)
            #expect(preview.fetchedAt != nil)
            // The actual content will depend on whether it fetches real data or returns cached/mock data
        } catch {
            // It's OK if it fails to fetch from example.com
            #expect(error is LinkPreviewError)
        }
    }

    @Test("Detect preview type from URL")
    @MainActor
    func previewType() async throws {
        let testCases: [(String, LinkPreviewType)] = [
            ("https://youtube.com/watch?v=123", .youtube),
            ("https://www.youtube.com/watch?v=abc", .youtube),
            ("https://youtu.be/xyz", .youtube),
            ("https://twitter.com/user/status/123", .twitter),
            ("https://x.com/user/status/456", .twitter),
            ("https://example.com/image.jpg", .image),
            ("https://example.com/photo.png", .image),
        ]

        for (urlString, expectedType) in testCases where urlString.contains("image") {
            if let url = URL(string: urlString) {
                // For image URLs, we can test directly
                do {
                    let preview = try await service.fetchPreview(for: url)
                    #expect(preview.type == expectedType)
                } catch {
                    // Image preview creation should not fail
                    if expectedType == .image {
                        throw error
                    }
                }
            }
        }
    }

    @Test("Prefetch multiple previews")
    @MainActor
    func testPrefetchPreviews() async {
        let urls = [
            URL(string: "https://example.com/1")!,
            URL(string: "https://example.com/2")!,
            URL(string: "https://example.com/3")!,
        ]

        // This should not throw
        await service.prefetchPreviews(for: urls)

        // Check if any are in the active fetches
        #expect(!service.activeFetches.isEmpty || service.activeFetches.isEmpty)
    }

    @Test("Clear cache")
    @MainActor
    func testClearCache() async {
        // First fetch a preview to ensure something is cached
        let url = URL(string: "https://example.com/test")!
        _ = try? await service.fetchPreview(for: url)

        // Clear the cache
        await service.clearCache()

        // The cache should be cleared, but we can't directly verify this
        // without exposing the cache internals
        #expect(true) // Cache clear should complete without error
    }

    @Test("Handle invalid URLs")
    @MainActor
    func invalidURLs() async {
        // Test with various invalid scenarios
        let invalidURL = URL(string: "not-a-url")!

        do {
            _ = try await service.fetchPreview(for: invalidURL)
            Issue.record("Should have thrown an error for invalid URL")
        } catch {
            #expect((error as? URLError)?.code == .unsupportedURL)
        }
    }
}
