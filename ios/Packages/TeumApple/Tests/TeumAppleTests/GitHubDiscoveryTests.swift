import Foundation
import TeumCore
@testable import TeumApple
import XCTest

/// Exercise the production request/response path without access to a real account.
private final class DiscoveryClient: HTTPClient {
    var requests = [URLRequest]()
    var revoked = false
    var marker = Data([1, 2, 3])

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.host, "api.github.com")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertFalse(url.absoluteString.contains("test-credential"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "token test-credential")
        func response(_ value: Any, _ status: Int = 200) throws -> (Data, HTTPURLResponse) {
            let body = try JSONSerialization.data(withJSONObject: value)
            return (body, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        func file(_ data: Data) throws -> (Data, HTTPURLResponse) {
            try response(["content": data.base64EncodedString(options: .lineLength64Characters)])
        }
        if revoked { return try response(["message": "revoked"], 401) }
        if url.path == "/user" { return try response(["login": "writer"]) }
        if url.path == "/user/repos" {
            let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            XCTAssertTrue(parts.contains(URLQueryItem(name: "type", value: "owner")))
            if parts.contains(URLQueryItem(name: "page", value: "1")) {
                return try response(Array(repeating: ["name": "unrelated"], count: 100))
            }
            XCTAssertTrue(parts.contains(URLQueryItem(name: "page", value: "2")))
            func candidate(_ name: String, _ owner: String = "writer", _ hidden: Bool = true) -> [String: Any] {
                ["name": "mono-backup-" + name, "private": hidden, "owner": ["login": owner]]
            }
            return try response([candidate("public", "writer", false), candidate("foreign", "other"),
                                 candidate("broken"), candidate("valid"), candidate("valid")])
        }
        if url.path.hasSuffix("/" + BackupConfig.FilePaths.markerFile) { return try file(marker) }
        if url.path.contains("mono-backup-broken") { return try file(Data("invalid".utf8)) }
        if url.path.hasSuffix("/metadata.json") { return try response(["message": "missing"], 404) }
        if url.path.hasSuffix("/manifest.json") {
            return try file(JSONSerialization.data(withJSONObject: ["noteCount": 21, "version": SyncFormatVersion.manifest]))
        }
        XCTFail("Unexpected request \(url.path)")
        return try response([:], 404)
    }
}

private struct CreationClient: HTTPClient {
    let status: Int
    var headers = [String: String]()

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/user/repos")
        return (Data("{}".utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
    }
}

final class GitHubDiscoveryTests: XCTestCase {
    func testCreationDeniedPointsToANewTokenButRateLimitDoesNot() async throws {
        func failure(_ client: CreationClient) async -> GitHubAPIError? {
            do {
                _ = try await GitHubAPI(token: nil, client: client)
                    .createRepository(name: "mono-backup-test", isPrivate: true, token: "test-credential")
                return nil
            } catch { return error as? GitHubAPIError }
        }
        for status in [403, 404] {
            guard case .repositoryCreationDenied? = await failure(CreationClient(status: status)) else {
                XCTFail("HTTP \(status) must point to a new token")
                continue
            }
        }
        XCTAssertTrue(GitHubAPIError.repositoryCreationDenied.localizedDescription.contains("Create a token"))
        for client in [CreationClient(status: 403, headers: ["X-RateLimit-Remaining": "0"]),
                       CreationClient(status: 403, headers: ["Retry-After": "30"]), CreationClient(status: 422)] {
            guard case .httpError(client.status)? = await failure(client) else {
                XCTFail("HTTP \(client.status) is not a missing permission")
                continue
            }
        }
    }

    func testPagedDiscoveryIsReadOnlyAndIsolatesDamagedBackups() async throws {
        let client = DiscoveryClient()
        let detector = GitHubBackupDetector(client: client)
        let account = try await detector.discover(token: "test-credential")
        XCTAssertEqual(account.login, "writer")
        XCTAssertEqual(account.repositories.map(\.name), ["mono-backup-valid"])
        XCTAssertEqual(account.repositories.first?.notesCount, 21)
        XCTAssertEqual(account.unavailable, ["mono-backup-broken"])
        XCTAssertFalse(client.requests.contains { request in
            let path = request.url?.path ?? ""
            return path.contains("-foreign") || path.contains("-public")
        })
        let repo = try XCTUnwrap(account.repositories.first)
        let seed = try BackupCodec.generateSeed()
        client.marker = try BackupCodec(seed: seed).seal(BackupMarkerFile().toData())
        let valid = try await detector.validateSeedForRepository(seed: seed, repository: repo, token: "test-credential")
        let other = try await detector.validateSeedForRepository(seed: BackupCodec.generateSeed(),
                                                                   repository: repo, token: "test-credential")
        XCTAssertTrue(valid)
        XCTAssertFalse(other)
    }

    func testRejectedTokenCannotStartDiscovery() async throws {
        let client = DiscoveryClient()
        let detector = GitHubBackupDetector(client: client)
        do {
            _ = try await detector.discover(token: "bad\nheader")
            XCTFail("Header control characters must fail before transport")
        } catch GitHubAPIError.missingCredentials {}
        XCTAssertTrue(client.requests.isEmpty)
        client.revoked = true
        do {
            _ = try await detector.discover(token: "test-credential")
            XCTFail("An expired credential must not be reported as an empty account")
        } catch GitHubAPIError.httpError(statusCode: 401) {}
        XCTAssertEqual(client.requests.count, 1)
    }

    func testAccountMismatchCannotProceedToRepository() async throws {
        let client = DiscoveryClient()
        do {
            _ = try await GitHubBackupDetector.verifyAccount(api: GitHubAPI(token: nil, client: client),
                                                              token: "test-credential", expectedOwner: "another")
            XCTFail("Renewal must keep the original account")
        } catch GitHubRevision.Failure.invalidRepository {}
        XCTAssertEqual(client.requests.count, 1)
    }
}
