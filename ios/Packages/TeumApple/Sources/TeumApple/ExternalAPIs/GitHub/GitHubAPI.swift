import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

public protocol HTTPClient {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public final class URLSessionHTTPClient: HTTPClient {
    private let session: URLSession
    public init(session: URLSession? = nil) {
        if let session { self.session = session; return }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 300
        self.session = URLSession(configuration: config)
    }
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, httpResponse)
    }
}

public final class GitHubAPI {
    private let token: String?
    private let username: String?
    let client: HTTPClient

    public init(token: String?, username: String? = nil, client: HTTPClient = URLSessionHTTPClient()) {
        self.token = token
        self.username = username
        self.client = client
    }

    struct CreateRepo: Encodable { let name: String; let `private`: Bool }

    /// Check if a repository exists without creating it
    /// WARNING: This method used to automatically create repos on 404 - that behavior has been removed
    /// to prevent unintended repository creation during sync operations
    public func checkRepoExists(named repo: String) async throws -> Bool {
        guard let token, let username else {
            throw NSError(domain: "GitHubAPI", code: -1, userInfo: [NSLocalizedDescriptionKey: "Missing credentials"])
        }

        guard let getUrl = URL(string: "https://api.github.com/repos/\(username)/\(repo)") else {
            throw URLError(.badURL)
        }
        var get = URLRequest(url: getUrl)
        get.httpMethod = "GET"
        get.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        let (_, response) = try await client.send(get)

        if response.statusCode == 404 {
            // Repository doesn't exist - DO NOT create it automatically
            return false
        } else if response.statusCode == 200 {
            // Repository exists
            return true
        } else {
            // Some other error occurred
            throw NSError(domain: "GitHubAPI", code: response.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Failed to check repository: HTTP \(response.statusCode)"])
        }
    }

    /// DEPRECATED: Use checkRepoExists instead
    /// This method automatically creates repos which can cause 422 errors
    @available(*, deprecated, message: "Use checkRepoExists instead - this method causes unintended repository creation")
    public func ensureRepoExists(named repo: String) async throws {
        _ = try await checkRepoExists(named: repo)
    }
}
