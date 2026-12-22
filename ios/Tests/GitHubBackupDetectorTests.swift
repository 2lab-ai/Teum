import Foundation
@testable import TeumApple
@testable import Mono
import XCTest

// URLProtocol mock to intercept GitHub API HTTP calls
final class MockURLProtocol: URLProtocol {
    static var requestHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool {
        // Intercept all requests to api.github.com
        request.url?.host == "api.github.com"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = MockURLProtocol.requestHandler else {
            client?.urlProtocol(self, didFailWithError: NSError(domain: "MockURLProtocol", code: -1))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {
        // no-op
    }
}

final class GitHubBackupDetectorTests: XCTestCase {
    /// The detector's own session ignores registered protocols, so the mock goes into its client.
    private func makeDetector() -> GitHubBackupDetector {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        return GitHubBackupDetector(client: URLSessionHTTPClient(session: URLSession(configuration: configuration)))
    }

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    // Helper to prepare an encrypted marker JSON payload as GitHub Contents API would return
    private func makeEncryptedMarkerContent(seedWords: [String]) throws -> Data {
        let marker = BackupMarkerFile(backupType: .automatic)
        let plain = try marker.toData()
        let adapter = try EncryptionAdapter(seedWords: seedWords)
        guard let cipher = adapter.encrypt(plain) else {
            throw NSError(domain: "Test", code: -10, userInfo: [NSLocalizedDescriptionKey: "Encryption failed in test"])
        }
        let json: [String: Any] = [
            "content": cipher.base64EncodedString(),
            "encoding": "base64",
        ]
        return try JSONSerialization.data(withJSONObject: json)
    }

    @MainActor
    func testValidateSeed_succeedsWithCorrectSeed() async throws {
        let owner = "owner"
        let repo = "repo"
        let path = ".2lab-backup.json"

        let seed = Array(repeating: "abandon", count: 20)
        let payload = try makeEncryptedMarkerContent(seedWords: seed)

        MockURLProtocol.requestHandler = { request in
            guard let url = request.url else { throw URLError(.badURL) }
            // Expect GitHub Contents API URL
            XCTAssertEqual(url.path, "/repos/\(owner)/\(repo)/contents/\(path)")
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [
                "Content-Type": "application/json",
            ])!
            return (response, payload)
        }

        let detector = makeDetector()
        let repoInfo = GitHubBackupDetector.BackupRepository(
            id: "\(owner)/\(repo)",
            name: repo,
            owner: owner,
            createdAt: Date(),
            lastSync: Date(),
            notesCount: 1,
            hasMarkerFile: true,
            size: 1234,
            isPrivate: true
        )

        let result = try await detector.validateSeedForRepository(
            seed: seed.joined(separator: " "),
            repository: repoInfo,
            token: "dummy-token"
        )
        XCTAssertTrue(result)
    }

    @MainActor
    func testValidateSeed_failsAndLogsIntegrityOnWrongSeed() async throws {
        let owner = "owner"
        let repo = "repo"
        let path = ".2lab-backup.json"

        // Encrypt with seedA, validate with seedB → should return false (integrity/decryption failure)
        let seedA = Array(repeating: "abandon", count: 20)
        let seedB = Array(repeating: "ability", count: 20)
        let payload = try makeEncryptedMarkerContent(seedWords: seedA)

        MockURLProtocol.requestHandler = { request in
            guard let url = request.url else { throw URLError(.badURL) }
            XCTAssertEqual(url.path, "/repos/\(owner)/\(repo)/contents/\(path)")
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [
                "Content-Type": "application/json",
            ])!
            return (response, payload)
        }

        let detector = makeDetector()
        let repoInfo = GitHubBackupDetector.BackupRepository(
            id: "\(owner)/\(repo)",
            name: repo,
            owner: owner,
            createdAt: Date(),
            lastSync: Date(),
            notesCount: 1,
            hasMarkerFile: true,
            size: 1234,
            isPrivate: true
        )

        let result = try await detector.validateSeedForRepository(
            seed: seedB.joined(separator: " "),
            repository: repoInfo,
            token: "dummy-token"
        )
        XCTAssertFalse(result)
    }

    // Simulate the exact save-then-validate flow: create marker JSON, encrypt it (as save path does),
    // serve it via GitHub Contents API stub with line-wrapped base64, then validate with same seed.
    @MainActor
    func testValidateSeed_savedMarkerRoundTripWithWrappedBase64_succeeds() async throws {
        let owner = "owner"
        let repo = "repo"
        let path = ".2lab-backup.json"

        let seed = Array(repeating: "abandon", count: 20)

        // Create marker JSON as in save path
        let markerPlain = try BackupMarkerFile(backupType: .automatic).toData()
        // Encrypt using same adapter the save path uses
        let enc = try EncryptionAdapter(seedWords: seed)
        guard let cipher = enc.encrypt(markerPlain) else { XCTFail("Encryption failed"); return }

        // GitHub API returns base64 with newline breaks; wrap to simulate
        let b64 = cipher.base64EncodedString()
        let wrapped = b64.enumerated().map { idx, ch in
            (idx + 1) % 60 == 0 ? "\(ch)\n" : String(ch)
        }.joined()

        let payload = try JSONSerialization.data(withJSONObject: [
            "content": wrapped,
            "encoding": "base64",
        ])

        MockURLProtocol.requestHandler = { request in
            guard let url = request.url else { throw URLError(.badURL) }
            XCTAssertEqual(url.path, "/repos/\(owner)/\(repo)/contents/\(path)")
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [
                "Content-Type": "application/json",
            ])!
            return (response, payload)
        }

        let detector = makeDetector()
        let repoInfo = GitHubBackupDetector.BackupRepository(
            id: "\(owner)/\(repo)",
            name: repo,
            owner: owner,
            createdAt: Date(),
            lastSync: Date(),
            notesCount: 1,
            hasMarkerFile: true,
            size: 1234,
            isPrivate: true
        )

        let result = try await detector.validateSeedForRepository(
            seed: seed.joined(separator: " "),
            repository: repoInfo,
            token: "dummy-token"
        )
        XCTAssertTrue(result)
    }
}
