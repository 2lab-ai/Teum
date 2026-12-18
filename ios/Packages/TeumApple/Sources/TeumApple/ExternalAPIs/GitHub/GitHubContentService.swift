import Foundation

/// Unified service for GitHub content operations with retry logic and conflict resolution
public final class GitHubContentService {
    private let repositoryManager: GitHubRepositoryManagerProtocol
    private let keychainService: KeychainServiceProtocol

    public static let shared = GitHubContentService()

    public init(
        repositoryManager: GitHubRepositoryManagerProtocol = GitHubRepositoryManager(),
        keychainService: KeychainServiceProtocol = KeychainService.shared
    ) {
        self.repositoryManager = repositoryManager
        self.keychainService = keychainService
    }

    // MARK: - Public API

    /// Upload data to GitHub with automatic conflict resolution
    public func upload(
        data: Data,
        to path: String,
        commitMessage: String? = nil
    ) async throws {
        guard let token = keychainService.load(forKey: BackupConfig.KeychainKeys.githubToken),
              let username = keychainService.load(forKey: BackupConfig.KeychainKeys.githubUsername),
              let repoName = UserDefaults.standard.string(forKey: BackupConfig.UserDefaultsKeys.githubRepoName)
        else {
            throw GitHubContentError.missingCredentials
        }

        let message = commitMessage ?? BackupConfig.CommitMessages.updateBackup()

        try await repositoryManager.uploadToGitHub(
            data,
            path: path,
            token: token,
            repoName: repoName,
            username: username
        )

        MonoLogger.sync.info("Successfully uploaded to \(path)")
    }

    /// Download data from GitHub
    public func download(
        from path: String
    ) async throws -> Data {
        guard let token = keychainService.load(forKey: BackupConfig.KeychainKeys.githubToken),
              let username = keychainService.load(forKey: BackupConfig.KeychainKeys.githubUsername),
              let repoName = UserDefaults.standard.string(forKey: BackupConfig.UserDefaultsKeys.githubRepoName)
        else {
            throw GitHubContentError.missingCredentials
        }

        let data = try await repositoryManager.downloadFromGitHub(
            path: path,
            token: token,
            repoName: repoName,
            username: username
        )

        MonoLogger.sync.info("Successfully downloaded from \(path)")
        return data
    }

    /// Update existing file with conflict resolution
    public func update(
        data: Data,
        at path: String,
        resolveConflicts: ConflictResolution = .preferLocal
    ) async throws {
        guard let token = keychainService.load(forKey: BackupConfig.KeychainKeys.githubToken),
              let username = keychainService.load(forKey: BackupConfig.KeychainKeys.githubUsername),
              let repoName = UserDefaults.standard.string(forKey: BackupConfig.UserDefaultsKeys.githubRepoName)
        else {
            throw GitHubContentError.missingCredentials
        }

        // Check if file exists and handle conflicts
        do {
            let existingData = try await download(from: path)

            switch resolveConflicts {
            case .preferLocal:
                // Just upload our version
                try await upload(data: data, to: path)

            case .preferRemote:
                // Keep remote version, don't upload
                MonoLogger.sync.info("Keeping remote version of \(path)")
                return

            case let .merge(merger):
                // Custom merge logic
                let mergedData = try await merger(existingData, data)
                try await upload(data: mergedData, to: path)
            }
        } catch {
            // File doesn't exist, create it
            try await upload(data: data, to: path)
        }
    }

    /// Delete a file from GitHub
    public func delete(at path: String) async throws {
        guard let token = keychainService.load(forKey: BackupConfig.KeychainKeys.githubToken),
              let username = keychainService.load(forKey: BackupConfig.KeychainKeys.githubUsername),
              let repoName = UserDefaults.standard.string(forKey: BackupConfig.UserDefaultsKeys.githubRepoName)
        else {
            throw GitHubContentError.missingCredentials
        }

        // Implementation would require adding delete support to GitHubAPI
        throw GitHubContentError.notImplemented("Delete operation for \(path)")
    }

    /// Check if a file exists
    public func exists(at path: String) async -> Bool {
        do {
            _ = try await download(from: path)
            return true
        } catch {
            return false
        }
    }

    /// List files in a directory
    public func listFiles(in directory: String = "") async throws -> [String] {
        guard let token = keychainService.load(forKey: BackupConfig.KeychainKeys.githubToken),
              let username = keychainService.load(forKey: BackupConfig.KeychainKeys.githubUsername),
              let repoName = UserDefaults.standard.string(forKey: BackupConfig.UserDefaultsKeys.githubRepoName)
        else {
            throw GitHubContentError.missingCredentials
        }

        // This would require implementing directory listing in GitHubAPI
        throw GitHubContentError.notImplemented("List files in \(directory)")
    }

    // MARK: - Repository Management

    /// Create a new repository if it doesn't exist
    public func ensureRepositoryExists() async throws {
        guard let token = keychainService.load(forKey: BackupConfig.KeychainKeys.githubToken) else {
            throw GitHubContentError.missingCredentials
        }

        let repoName = BackupConfig.Repository.primaryRepoName

        do {
            try await repositoryManager.createRepository(
                name: repoName,
                token: token
            )

            // Update stored repo name
            UserDefaults.standard.set(repoName, forKey: BackupConfig.UserDefaultsKeys.githubRepoName)
            MonoLogger.sync.info("Created repository: \(repoName)")
        } catch {
            // Repository might already exist, which is fine
            MonoLogger.sync.info("Repository creation failed (may already exist): \(error.localizedDescription)")
        }
    }

    /// Find existing backup repository
    public func findExistingRepository() async throws -> String? {
        guard let token = keychainService.load(forKey: BackupConfig.KeychainKeys.githubToken),
              let username = keychainService.load(forKey: BackupConfig.KeychainKeys.githubUsername)
        else {
            throw GitHubContentError.missingCredentials
        }

        // Try each possible repository name
        for repoName in BackupConfig.Repository.possibleRepoNames {
            do {
                // Only consider canonical primary backup path
                _ = try await repositoryManager.downloadFromGitHub(
                    path: BackupConfig.FilePaths.primaryBackupFile,
                    token: token,
                    repoName: repoName,
                    username: username
                )

                MonoLogger.sync.info("Found existing repository: \(repoName)")
                return repoName
            } catch {
                continue
            }
        }

        return nil
    }

    // MARK: - Batch Operations

    /// Upload multiple files efficiently
    public func uploadBatch(
        files: [(path: String, data: Data)],
        progress: ((Double) -> Void)? = nil
    ) async throws {
        let total = files.count
        var completed = 0

        for file in files {
            try await upload(data: file.data, to: file.path)
            completed += 1
            progress?(Double(completed) / Double(total))
        }
    }

    /// Download multiple files efficiently
    public func downloadBatch(
        paths: [String],
        progress: ((Double) -> Void)? = nil
    ) async throws -> [String: Data] {
        var results: [String: Data] = [:]
        let total = paths.count
        var completed = 0

        for path in paths {
            do {
                let data = try await download(from: path)
                results[path] = data
            } catch {
                MonoLogger.sync.warning("Failed to download \(path): \(error.localizedDescription)")
            }
            completed += 1
            progress?(Double(completed) / Double(total))
        }

        return results
    }

    /// Upload multiple files as a single commit (non-orphan)
    public func uploadBatchAsSingleCommit(
        files: [(path: String, data: Data)],
        commitMessage: String? = nil,
        branch: String = "main"
    ) async throws {
        guard !files.isEmpty else { return }
        guard let token = keychainService.load(forKey: BackupConfig.KeychainKeys.githubToken),
              let username = keychainService.load(forKey: BackupConfig.KeychainKeys.githubUsername),
              let repoName = UserDefaults.standard.string(forKey: BackupConfig.UserDefaultsKeys.githubRepoName)
        else {
            throw GitHubContentError.missingCredentials
        }
        let message = commitMessage ?? BackupConfig.CommitMessages.updateBackup()
        try await repositoryManager.uploadFilesAsCommit(
            files,
            token: token,
            repoName: repoName,
            username: username,
            commitMessage: message,
            branch: branch
        )
    }
}

// MARK: - Conflict Resolution

public enum ConflictResolution {
    case preferLocal
    case preferRemote
    case merge((Data, Data) async throws -> Data)
}

// MARK: - Errors

public enum GitHubContentError: LocalizedError {
    case missingCredentials
    case repositoryNotFound
    case fileNotFound
    case uploadFailed(String)
    case downloadFailed(String)
    case conflictResolutionFailed
    case notImplemented(String)

    public var errorDescription: String? {
        switch self {
        case .missingCredentials:
            "GitHub credentials not found. Please authenticate first."
        case .repositoryNotFound:
            "GitHub repository not found."
        case .fileNotFound:
            "File not found in repository."
        case let .uploadFailed(message):
            "Upload failed: \(message)"
        case let .downloadFailed(message):
            "Download failed: \(message)"
        case .conflictResolutionFailed:
            "Failed to resolve file conflict."
        case let .notImplemented(operation):
            "Operation not implemented: \(operation)"
        }
    }
}
