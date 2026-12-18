import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

@available(iOS 13.0, macOS 12.0, *)
public final class GitHubAPIClient {
    private let token: String?
    private let username: String?
    private let client: HTTPClient

    public init(token: String?, username: String? = nil, client: HTTPClient? = nil) {
        self.token = token
        self.username = username
        self.client = client ?? URLSessionHTTPClient()
    }

    private struct CreateRepo: Encodable {
        let name: String
        let `private`: Bool
    }

    /// Check if a repository exists without creating it
    /// WARNING: This method used to automatically create repos on 404 - that behavior has been removed
    /// to prevent unintended repository creation during sync operations
    public func checkRepoExists(named repo: String) async throws -> Bool {
        guard let token, let username else {
            throw GitHubAPIError.missingCredentials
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
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }
    }

    /// DEPRECATED: Use checkRepoExists instead
    /// This method automatically creates repos which can cause 422 errors
    @available(*, deprecated, message: "Use checkRepoExists instead - this method causes unintended repository creation")
    public func ensureRepoExists(named repo: String) async throws {
        _ = try await checkRepoExists(named: repo)
    }

    public func deleteFile(path: String, sha: String, repo: String, message: String) async throws {
        guard let token, let username else {
            throw GitHubAPIError.missingCredentials
        }

        guard let url = URL(string: "https://api.github.com/repos/\(username)/\(repo)/contents/\(path)") else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let deleteData: [String: Any] = [
            "message": message,
            "sha": sha,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: deleteData)

        let (_, response) = try await client.send(request)

        guard response.statusCode == 200 else {
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }
    }
}
