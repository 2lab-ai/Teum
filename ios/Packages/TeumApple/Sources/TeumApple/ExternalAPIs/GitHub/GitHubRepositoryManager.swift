import Foundation

/// Manages GitHub repository operations with retry logic and error handling
public final class GitHubRepositoryManager: GitHubRepositoryManagerProtocol {
    private let api: GitHubAPI
    private let retryPolicy: RetryPolicy
    public struct RetryPolicy {
        let maxAttempts: Int
        let backoffMultiplier: Double
        let initialDelay: TimeInterval

        public static let `default` = RetryPolicy(
            maxAttempts: 3,
            backoffMultiplier: 2.0,
            initialDelay: 1.0
        )
    }

    public init(retryPolicy: RetryPolicy = .default) {
        api = GitHubAPI()
        self.retryPolicy = retryPolicy
    }

    public func createRepository(name: String, token: String) async throws {
        let repoData: [String: Any] = [
            "name": name,
            "private": BackupConfig.Repository.isPrivate,
            "description": BackupConfig.Repository.repoDescription,
            "auto_init": BackupConfig.Repository.autoInit,
        ]

        try await withRetry {
            _ = try await self.api.createRepository(token: token, repoData: repoData)
        }
    }

    public func uploadToGitHub(
        _ data: Data,
        path: String,
        token: String,
        repoName: String,
        username: String
    ) async throws {
        // Individual file upload logic (always used now)
        let message = BackupConfig.CommitMessages.updateBackup()
        let content = data.base64EncodedString()

        let fileData: [String: Any] = [
            "message": message,
            "content": content,
        ]

        // Try to update existing file first
        do {
            let existingFile = try await api.getFileContents(
                owner: username,
                repo: repoName,
                path: path,
                token: token
            )

            // Update existing file
            var updateData = fileData
            updateData["sha"] = existingFile["sha"]

            do {
                try await withRetry {
                    _ = try await self.api.updateFile(
                        owner: username,
                        repo: repoName,
                        path: path,
                        token: token,
                        fileData: updateData
                    )
                }
            } catch {
                // On 422 or update error, refetch SHA and retry once; else fallback to create
                do {
                    let refreshed = try await api.getFileContents(
                        owner: username,
                        repo: repoName,
                        path: path,
                        token: token
                    )
                    var updateData2 = fileData
                    updateData2["sha"] = refreshed["sha"]
                    try await withRetry {
                        _ = try await self.api.updateFile(
                            owner: username,
                            repo: repoName,
                            path: path,
                            token: token,
                            fileData: updateData2
                        )
                    }
                } catch {
                    // Fallback to create (in case previous file was deleted between calls)
                    try await withRetry {
                        _ = try await self.api.createFile(
                            owner: username,
                            repo: repoName,
                            path: path,
                            token: token,
                            fileData: fileData
                        )
                    }
                }
            }
        } catch {
            // File doesn't exist, attempt to create; if a concurrent writer created it in the meantime (409), fetch SHA and update
            do {
                try await withRetry {
                    _ = try await self.api.createFile(
                        owner: username,
                        repo: repoName,
                        path: path,
                        token: token,
                        fileData: fileData
                    )
                }
            } catch {
                // Try to resolve potential conflict by updating with latest SHA
                do {
                    let existing = try await api.getFileContents(
                        owner: username,
                        repo: repoName,
                        path: path,
                        token: token
                    )
                    var updateData = fileData
                    updateData["sha"] = existing["sha"]
                    try await withRetry {
                        _ = try await self.api.updateFile(
                            owner: username,
                            repo: repoName,
                            path: path,
                            token: token,
                            fileData: updateData
                        )
                    }
                } catch {
                    throw error
                }
            }
        }
    }

    public func downloadFromGitHub(
        path: String,
        token: String,
        repoName: String,
        username: String
    ) async throws -> Data {
        let fileContents = try await withRetry {
            try await self.api.getFileContents(
                owner: username,
                repo: repoName,
                path: path,
                token: token
            )
        }

        // Attempt to decode inline content if present and non-empty
        if let size = fileContents["size"] as? Int, size > 0,
           let content = fileContents["content"] as? String
        {
            let cleanContent = content.replacingOccurrences(of: "\n", with: "")
            if let data = Data(base64Encoded: cleanContent), !data.isEmpty {
                return data
            }
            // Fallback to raw download if inline is empty/truncated
        }

        // Fallback: request raw content via Contents API (supports large files)
        do {
            let raw = try await withRetry {
                try await self.api.getRawFileContents(
                    owner: username,
                    repo: repoName,
                    path: path,
                    token: token,
                    ref: "main"
                )
            }
            return raw
        } catch {
            // Last resort: attempt direct raw.githubusercontent.com URL
            let rawURL = URL(string: "https://raw.githubusercontent.com/\(username)/\(repoName)/main/\(path)")!
            var request = URLRequest(url: rawURL)
            request.httpMethod = "GET"
            // raw.githubusercontent.com doesn't require auth for public repos; for private, token-based GitHub API raw was already tried
            let (data, response) = try await URLSessionHTTPClient().send(request)
            guard response.statusCode == 200 else {
                throw GitHubRepositoryError.invalidResponse("Failed to fetch raw content for \(path)")
            }
            return data
        }
    }

    /// Delete a file from GitHub (requires current file SHA)
    public func deleteFromGitHub(
        path: String,
        token: String,
        repoName: String,
        username: String,
        message: String = "Delete file"
    ) async throws {
        // Get current file info to obtain SHA
        let fileInfo = try await withRetry {
            try await self.api.getFileContents(
                owner: username,
                repo: repoName,
                path: path,
                token: token
            )
        }
        guard let sha = fileInfo["sha"] as? String else {
            throw GitHubRepositoryError.invalidResponse("Missing SHA for file at \(path)")
        }
        _ = try await withRetry {
            try await self.api.deleteFile(
                owner: username,
                repo: repoName,
                path: path,
                sha: sha,
                token: token,
                message: message
            )
        }
    }

    /// Upload multiple files as a single atomic commit using Git Data API
    public func uploadFilesAsCommit(
        _ files: [(path: String, data: Data)],
        token: String,
        repoName: String,
        username: String,
        commitMessage: String,
        branch: String = "main"
    ) async throws {
        // For small sets of files (notes, metadata), use proper batch commit
        // For large media files, fall back to individual uploads for performance

        // Check file sizes to determine strategy
        let totalSize = files.reduce(0) { $0 + $1.data.count }
        let maxBatchSize = 10 * 1024 * 1024 // 10MB threshold for batch commits

        if totalSize > maxBatchSize || files.count > 50 {
            // Fall back to individual uploads for large payloads
            MonoLogger.sync.info("Using individual uploads for \(files.count) files (total size: \(totalSize) bytes)")
            for file in files {
                try await uploadToGitHub(
                    file.data,
                    path: file.path,
                    token: token,
                    repoName: repoName,
                    username: username
                )
            }
            return
        }

        // Use batch commit for small files
        MonoLogger.sync.info("Creating single commit for \(files.count) files")

        // 1. Get current branch reference
        let refPath = "heads/\(branch)"
        let reference = try await api.getReference(
            owner: username,
            repo: repoName,
            ref: refPath,
            token: token
        )

        guard let refObject = reference["object"] as? [String: Any],
              let currentCommitSha = refObject["sha"] as? String
        else {
            throw GitHubRepositoryError.invalidResponse("Failed to get current branch HEAD")
        }

        // 2. Get the current commit to find base tree
        let currentCommit = try await api.getCommit(
            owner: username,
            repo: repoName,
            sha: currentCommitSha,
            token: token
        )

        guard let currentTree = currentCommit["tree"] as? [String: Any],
              let baseTreeSha = currentTree["sha"] as? String
        else {
            throw GitHubRepositoryError.invalidResponse("Failed to get base tree SHA")
        }

        // 3. Create blobs for all files
        var treeItems: [[String: Any]] = []

        for file in files {
            let blobContent = file.data.base64EncodedString()
            let blob = try await api.createBlob(
                owner: username,
                repo: repoName,
                content: blobContent,
                encoding: "base64",
                token: token
            )

            guard let blobSha = blob["sha"] as? String else {
                throw GitHubRepositoryError.invalidResponse("Failed to create blob for \(file.path)")
            }

            // Add to tree items
            treeItems.append([
                "path": file.path,
                "mode": "100644", // Regular file
                "type": "blob",
                "sha": blobSha,
            ])
        }

        // 4. Create new tree with all blobs
        let newTree = try await api.createTree(
            owner: username,
            repo: repoName,
            baseTree: baseTreeSha,
            tree: treeItems,
            token: token
        )

        guard let newTreeSha = newTree["sha"] as? String else {
            throw GitHubRepositoryError.invalidResponse("Failed to create new tree")
        }

        // 5. Create a single commit with all changes
        let newCommit = try await api.createCommit(
            owner: username,
            repo: repoName,
            message: commitMessage,
            tree: newTreeSha,
            parents: [currentCommitSha],
            token: token
        )

        guard let newCommitSha = newCommit["sha"] as? String else {
            throw GitHubRepositoryError.invalidResponse("Failed to create commit")
        }

        // 6. Update branch reference to point to new commit
        _ = try await api.updateReference(
            owner: username,
            repo: repoName,
            ref: refPath,
            sha: newCommitSha,
            force: false,
            token: token
        )

        MonoLogger.sync.info("Successfully created single commit with \(files.count) files")
    }

    // MARK: - Retry Logic

    private func withRetry<T>(
        operation: @escaping () async throws -> T
    ) async throws -> T {
        var lastError: Error?
        var delay = retryPolicy.initialDelay

        for attempt in 1 ... retryPolicy.maxAttempts {
            do {
                return try await operation()
            } catch {
                lastError = error

                // Check if error is retryable
                if !isRetryableError(error) {
                    throw error
                }

                // Don't sleep on the last attempt
                if attempt < retryPolicy.maxAttempts {
                    MonoLogger.sync.info("Attempt \(attempt) failed, retrying after \(delay)s...")
                    try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    delay *= retryPolicy.backoffMultiplier
                }
            }
        }

        throw lastError ?? GitHubRepositoryError.unknownError
    }

    private func isRetryableError(_ error: Error) -> Bool {
        // Determine if error is retryable based on type
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut, .networkConnectionLost, .notConnectedToInternet:
                return true
            default:
                return false
            }
        }

        // Check for HTTP status codes in NSError
        if let nsError = error as NSError?,
           let statusCode = nsError.userInfo["statusCode"] as? Int
        {
            // Only retry server errors (5xx), not client errors (4xx)
            return statusCode >= 500 && statusCode < 600
        }

        // Check for GitHubAPI errors with status codes
        if error.localizedDescription.contains("401") ||
            error.localizedDescription.contains("403") ||
            error.localizedDescription.contains("404") ||
            error.localizedDescription.contains("422")
        {
            // Don't retry client errors
            return false
        }

        // Default to NOT retryable for unknown errors (conservative approach)
        return false
    }
}

// MARK: - Repository Manager Errors

public enum GitHubRepositoryError: LocalizedError {
    case invalidFileContent
    case base64DecodingFailed
    case unknownError
    case invalidResponse(String)

    public var errorDescription: String? {
        switch self {
        case .invalidFileContent:
            "Invalid file content received from GitHub"
        case .base64DecodingFailed:
            "Failed to decode base64 content"
        case .unknownError:
            "An unknown error occurred"
        case let .invalidResponse(details):
            "Invalid GitHub API response: \(details)"
        }
    }
}
