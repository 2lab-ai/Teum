import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

// MARK: - Extended GitHub API Methods

public extension GitHubAPI {
    // Convenience initializer for when we don't know the username yet
    convenience init() {
        self.init(token: "", username: "", client: URLSessionHTTPClient())
    }

    // Get current authenticated user
    func getCurrentUser(token: String) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "https://api.github.com/user")!)
        request.httpMethod = "GET"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await client.send(request)

        guard response.statusCode == 200 else {
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubAPIError.invalidResponse
        }

        return json
    }

    // List all repositories for the current authenticated user (owner repos, private included)
    func listAllUserRepositories(token: String, perPage: Int = 50) async throws -> [[String: Any]] {
        var allRepos: [[String: Any]] = []
        guard (1...100).contains(perPage) else { throw GitHubAPIError.invalidResponse }
        for page in 1...100 {
            try Task.checkCancellation()
            var components = URLComponents(string: "https://api.github.com/user/repos")!
            components.queryItems = [
                URLQueryItem(name: "type", value: "owner"),
                URLQueryItem(name: "per_page", value: String(perPage)),
                URLQueryItem(name: "page", value: String(page)),
            ]
            var request = URLRequest(url: components.url!)
            request.httpMethod = "GET"
            request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")

            let (data, response) = try await client.send(request)
            guard response.statusCode == 200 else {
                throw GitHubAPIError.httpError(statusCode: response.statusCode)
            }
            guard let repos = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                throw GitHubAPIError.invalidResponse
            }
            if repos.isEmpty { break }
            allRepos.append(contentsOf: repos)
            if repos.count < perPage { break }
            if page == 100 { throw GitHubAPIError.invalidResponse }
        }
        return allRepos
    }

    // Create a repository with simplified API
    func createRepository(
        name: String,
        isPrivate: Bool,
        token: String,
        description: String? = nil
    ) async throws -> [String: Any] {
        var repoData: [String: Any] = [
            "name": name,
            "private": isPrivate,
            "auto_init": true,
        ]

        if let description {
            repoData["description"] = description
        }

        return try await createRepository(token: token, repoData: repoData)
    }

    // Create a repository with raw data
    func createRepository(token: String, repoData: [String: Any]) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "https://api.github.com/user/repos")!)
        request.httpMethod = "POST"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: repoData)

        let (data, response) = try await client.send(request)

        guard response.statusCode == 201 else {
            let limited = response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" ||
                response.value(forHTTPHeaderField: "Retry-After") != nil
            // GitHub answers 404 here when a classic token lacks the repo scope.
            if [403, 404].contains(response.statusCode), !limited { throw GitHubAPIError.repositoryCreationDenied }
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubAPIError.invalidResponse
        }

        return json
    }

    // Get file contents
    func getFileContents(owner: String, repo: String, path: String, token: String) async throws -> [String: Any] {
        let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/contents/\(path)")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await client.send(request)

        guard response.statusCode == 200 else {
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubAPIError.invalidResponse
        }

        return json
    }

    // Create or update file
    func createFile(
        owner: String,
        repo: String,
        path: String,
        token: String,
        fileData: [String: Any]
    ) async throws -> [String: Any] {
        let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/contents/\(path)")!
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: fileData)

        let (data, response) = try await client.send(request)

        guard response.statusCode == 201 || response.statusCode == 200 else {
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubAPIError.invalidResponse
        }

        return json
    }

    // Update file (alias for createFile with same API endpoint)
    func updateFile(
        owner: String,
        repo: String,
        path: String,
        token: String,
        fileData: [String: Any]
    ) async throws -> [String: Any] {
        try await createFile(owner: owner, repo: repo, path: path, token: token, fileData: fileData)
    }

    // Upload file - simplified version for GitHubSyncService
    func uploadFile(_ request: GitHubFileUploadRequest) async throws {
        let token = request.token
        let repoName = request.repoName
        let path = request.path
        let content = request.content
        let message = request.message
        // Get username if not provided
        let userInfo = try await getCurrentUser(token: token)
        guard let username = userInfo["login"] as? String else {
            throw GitHubAPIError.missingData
        }

        // Check if file exists to get SHA
        var sha: String?
        do {
            let existing = try await getFileContents(owner: username, repo: repoName, path: path, token: token)
            sha = existing["sha"] as? String
        } catch {
            // File doesn't exist, which is fine
        }

        // Prepare file data
        var fileData: [String: Any] = [
            "message": message,
            "content": content.base64EncodedString(),
        ]

        if let sha {
            fileData["sha"] = sha
        }

        // Upload file
        _ = try await createFile(owner: username, repo: repoName, path: path, token: token, fileData: fileData)
    }

    // List contents of a directory
    func listContents(owner: String, repo: String, path: String, token: String) async throws -> [[String: Any]] {
        let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/contents/\(path)")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await client.send(request)

        guard response.statusCode == 200 else {
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }

        // The response for a directory is an array, not a dictionary
        guard let items = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw GitHubAPIError.invalidResponse
        }

        return items
    }

    // Get repository tree (alternative method for listing files)
    func getRepositoryTree(
        owner: String,
        repo: String,
        sha: String = "HEAD",
        recursive: Bool = true,
        token: String
    ) async throws -> [String: Any] {
        let recursiveParam = recursive ? 1 : 0
        let urlString = "https://api.github.com/repos/\(owner)/\(repo)/git/trees/\(sha)"
        let url = URL(string: "\(urlString)?recursive=\(recursiveParam)")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "GET"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await client.send(request)

        guard response.statusCode == 200 else {
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubAPIError.invalidResponse
        }

        return json
    }

    // Get repository information
    func getRepositoryInfo(owner: String, repo: String, token: String) async throws -> [String: Any] {
        let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "GET"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await client.send(request)

        guard response.statusCode == 200 else {
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubAPIError.invalidResponse
        }

        return json
    }

    // Get raw file contents via Contents API (Accept: raw)
    func getRawFileContents(owner: String, repo: String, path: String, token: String, ref: String = "main") async throws -> Data {
        // Use raw.githubusercontent.com for actual raw content
        // GitHub Contents API with Accept: raw still returns base64 for binary files
        let url = URL(string: "https://raw.githubusercontent.com/\(owner)/\(repo)/\(ref)/\(path)")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await client.send(request)
        guard response.statusCode == 200 else {
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }
        return data
    }

    // Delete a file
    func deleteFile(_ request: GitHubFileDeleteRequest) async throws -> [String: Any] {
        let owner = request.owner
        let repo = request.repo
        let path = request.path
        let sha = request.sha
        let token = request.token
        let message = request.message
        let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/contents/\(path)")!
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

        let (data, response) = try await client.send(request)

        guard response.statusCode == 200 else {
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubAPIError.invalidResponse
        }

        return json
    }

    // MARK: - Git Data API Methods for Batch Commits

    // Get reference (branch HEAD)
    func getReference(owner: String, repo: String, ref: String, token: String) async throws -> [String: Any] {
        let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/git/ref/\(ref)")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "GET"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await client.send(request)

        guard response.statusCode == 200 else {
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubAPIError.invalidResponse
        }

        return json
    }

    // Create a blob
    func createBlob(owner: String, repo: String, content: String, encoding: String = "base64", token: String) async throws -> [String: Any] {
        let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/git/blobs")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let blobData: [String: Any] = [
            "content": content,
            "encoding": encoding,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: blobData)

        let (data, response) = try await client.send(request)

        guard response.statusCode == 201 else {
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubAPIError.invalidResponse
        }

        return json
    }

    // Get commit
    func getCommit(owner: String, repo: String, sha: String, token: String) async throws -> [String: Any] {
        let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/git/commits/\(sha)")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "GET"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await client.send(request)

        guard response.statusCode == 200 else {
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubAPIError.invalidResponse
        }

        return json
    }

    // Create a tree
    func createTree(owner: String, repo: String, baseTree: String?, tree: [[String: Any]], token: String) async throws -> [String: Any] {
        let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/git/trees")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var treeData: [String: Any] = ["tree": tree]
        if let baseTree {
            treeData["base_tree"] = baseTree
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: treeData)

        let (data, response) = try await client.send(request)

        guard response.statusCode == 201 else {
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubAPIError.invalidResponse
        }

        return json
    }

    // Create a commit
    func createCommit(owner: String, repo: String, message: String, tree: String, parents: [String], token: String) async throws -> [String: Any] {
        let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/git/commits")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let commitData: [String: Any] = [
            "message": message,
            "tree": tree,
            "parents": parents,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: commitData)

        let (data, response) = try await client.send(request)

        guard response.statusCode == 201 else {
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubAPIError.invalidResponse
        }

        return json
    }

    // Update reference
    func updateReference(owner: String, repo: String, ref: String, sha: String, force: Bool = false, token: String) async throws -> [String: Any] {
        let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/git/refs/\(ref)")!
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let refData: [String: Any] = [
            "sha": sha,
            "force": force,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: refData)

        let (data, response) = try await client.send(request)

        guard response.statusCode == 200 else {
            throw GitHubAPIError.httpError(statusCode: response.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubAPIError.invalidResponse
        }

        return json
    }

    // MARK: - Backward Compatibility Methods

    // Upload file - original signature for backward compatibility
    func uploadFile(token: String, repoName: String, path: String, content: Data, message: String) async throws {
        let request = GitHubFileUploadRequest(token: token, repoName: repoName, path: path, content: content, message: message)
        try await uploadFile(request)
    }

    // Delete file - original signature for backward compatibility
    func deleteFile(
        owner: String,
        repo: String,
        path: String,
        sha: String,
        token: String,
        message: String = "Delete file"
    ) async throws -> [String: Any] {
        let request = GitHubFileDeleteRequest(owner: owner, repo: repo, path: path, sha: sha, token: token, message: message)
        return try await deleteFile(request)
    }
}

// MARK: - GitHub API Errors

public enum GitHubAPIError: LocalizedError {
    case httpError(statusCode: Int)
    case repositoryCreationDenied
    case invalidResponse
    case missingData
    case missingCredentials

    public var errorDescription: String? {
        switch self {
        case let .httpError(statusCode):
            switch statusCode {
            case 401:
                LanguageService.shared.localizedString(for: "Invalid GitHub token. Please check your Personal Access Token.")
            case 403:
                LanguageService.shared.localizedString(for: "Check token permissions for this private repository or the GitHub rate limit.")
            case 404:
                LanguageService.shared.localizedString(for: "Resource not found.")
            default:
                String(format: LanguageService.shared.localizedString(for: "GitHub API error (HTTP %d)"), statusCode)
            }
        case .repositoryCreationDenied:
            LanguageService.shared.localizedString(for: "This token can’t create a repository. Go back to Create a token and use a new one.")
        case .invalidResponse:
            LanguageService.shared.localizedString(for: "Invalid response from GitHub API")
        case .missingData:
            LanguageService.shared.localizedString(for: "Missing required data")
        case .missingCredentials:
            LanguageService.shared.localizedString(for: "Missing GitHub credentials (token or username)")
        }
    }
}

// MARK: - GitHub Request Objects

public struct GitHubFileUploadRequest {
    public let token: String
    public let repoName: String
    public let path: String
    public let content: Data
    public let message: String

    public init(token: String, repoName: String, path: String, content: Data, message: String) {
        self.token = token
        self.repoName = repoName
        self.path = path
        self.content = content
        self.message = message
    }
}

public struct GitHubFileDeleteRequest {
    public let owner: String
    public let repo: String
    public let path: String
    public let sha: String
    public let token: String
    public let message: String

    public init(owner: String, repo: String, path: String, sha: String,
                token: String, message: String = "Delete file")
    {
        self.owner = owner
        self.repo = repo
        self.path = path
        self.sha = sha
        self.token = token
        self.message = message
    }
}

// MARK: - GitHub File Info

public struct GitHubFileInfo {
    public let name: String
    public let path: String
    public let type: FileType
    public let size: Int
    public let sha: String

    public enum FileType: String {
        case file
        case dir
        case symlink
        case submodule
    }

    public init?(from dict: [String: Any]) {
        guard let name = dict["name"] as? String,
              let path = dict["path"] as? String,
              let typeString = dict["type"] as? String,
              let type = FileType(rawValue: typeString),
              let sha = dict["sha"] as? String
        else {
            return nil
        }

        self.name = name
        self.path = path
        self.type = type
        size = dict["size"] as? Int ?? 0
        self.sha = sha
    }
}
