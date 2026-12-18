import Foundation
import Testing

@testable import Mono

struct LinkDetectionTests {
    @Test("URL detection in text")
    func uRLDetection() {
        let testCases = [
            (
                text: "Check out https://example.com for more info",
                expectedURLCount: 1,
                expectedURL: "https://example.com"
            ),
            (
                text: "Visit http://github.com and https://apple.com today",
                expectedURLCount: 2,
                expectedURL: "http://github.com"
            ),
            (
                text: "No URLs here",
                expectedURLCount: 0,
                expectedURL: nil
            ),
            (
                text: "Email: test@example.com website: www.example.com",
                expectedURLCount: 2,
                expectedURL: "mailto:test@example.com"
            ),
        ]

        for testCase in testCases {
            let urls = testCase.text.detectedURLs
            #expect(urls.count == testCase.expectedURLCount)

            if let expectedURL = testCase.expectedURL,
               let firstRange = urls.first,
               let url = testCase.text.url(at: firstRange)
            {
                #expect(url.absoluteString.contains(expectedURL) || url.absoluteString == expectedURL)
            }
        }
    }

    @Test("URL extraction at specific range")
    func uRLExtraction() {
        let text = "Visit https://example.com for more information"
        let urls = text.detectedURLs

        #expect(urls.count == 1)

        if let range = urls.first,
           let url = text.url(at: range)
        {
            #expect(url.absoluteString == "https://example.com")
        }
    }

    @Test("Korean text with URLs")
    func koreanTextWithURLs() {
        let text = "더 많은 정보는 https://example.kr 에서 확인하세요"
        let urls = text.detectedURLs

        #expect(urls.count == 1)

        if let range = urls.first,
           let url = text.url(at: range)
        {
            #expect(url.absoluteString == "https://example.kr")
        }
    }

    @Test("Multiple URL formats")
    func multipleURLFormats() {
        let text = """
        Check these links:
        - https://example.com
        - http://test.org
        - www.google.com
        - ftp://files.example.com
        - teum://dday?id=123
        """

        let urls = text.detectedURLs
        #expect(urls.count >= 4) // At least 4 URLs should be detected
    }
}
