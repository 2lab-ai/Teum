#if os(iOS) && !EXTENSION
    import Foundation

    import TeumCore
    /// Service to detect and validate existing backup repositories
    @MainActor
    public class GitHubBackupDetector: ObservableObject {
        public init() {}

        // MARK: - Types

        public struct BackupRepository: Identifiable {
            public let id: String // Use repo name as ID
            public let name: String
            public let owner: String
            public let createdAt: Date
            public let lastSync: Date?
            public let notesCount: Int
            public let hasMarkerFile: Bool
            public let size: Int64 // in bytes
            public let isPrivate: Bool

            public var displaySize: String {
                ByteCountFormatter.string(fromByteCount: size, countStyle: .binary)
            }
        }

        public enum DetectionError: LocalizedError {
            case noToken
            case networkError(String)
            case invalidResponse
            case noBackupsFound

            public var errorDescription: String? {
                switch self {
                case .noToken:
                    "No GitHub token provided"
                case let .networkError(message):
                    "Network error: \(message)"
                case .invalidResponse:
                    "Invalid response from GitHub"
                case .noBackupsFound:
                    "No backup repositories found"
                }
            }
        }

        // MARK: - Properties

        @Published public var isScanning = false
        @Published public var detectedRepositories: [BackupRepository] = []
        @Published public var scanProgress: Double = 0.0
        @Published public var scanMessage = ""

        private let markerFileName = BackupConfig.FilePaths.markerFile

        // MARK: - Public Methods

        /// Scan for backup repositories with the given token
        public func scanForBackupRepositories(token: String) async throws -> [BackupRepository] {
            guard !token.isEmpty else {
                throw DetectionError.noToken
            }

            isScanning = true
            scanProgress = 0.0
            scanMessage = "Fetching repositories..."
            detectedRepositories = []

            defer {
                isScanning = false
            }

            MonoLogger.sync.info("🔎 [BackupDetector] Starting scan for backup repositories")
            // Get user info first
            let userInfo = try await GitHubAPI(token: token).getCurrentUser(token: token)
            guard let username = userInfo["login"] as? String else {
                MonoLogger.sync.error("❌ [BackupDetector] Failed to read username from /user API")
                throw DetectionError.invalidResponse
            }
            MonoLogger.sync.info("👤 [BackupDetector] Authenticated as \(username)")

            // List all repositories and keep only private
            scanMessage = "Scanning private repositories..."
            scanProgress = 0.2
            let reposJson = try await GitHubAPI(token: token, username: username).listAllUserRepositories(token: token, perPage: 100)
            let reposData = try JSONSerialization.data(withJSONObject: reposJson)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let allRepos = try decoder.decode([GitHubRepository].self, from: reposData)
            let repositories = allRepos.filter {
                $0.isPrivate && $0.owner.login.lowercased() == username.lowercased() && $0.name.hasPrefix("mono-backup-")
            }
            var backups: [BackupRepository] = []
            for (index, repo) in repositories.enumerated() {
                scanProgress = 0.2 + 0.6 * Double(index) / Double(repositories.count)
                scanMessage = "Checking \(repo.name)..."
                if let backup = try await fetchBackupDetails(repo: repo, token: token) {
                    backups.append(backup)
                }
            }
            // An empty backup is a valid sync target on a device with no notes yet.
            backups.sort { ($0.lastSync ?? $0.createdAt) > ($1.lastSync ?? $1.createdAt) }
            detectedRepositories = backups
            scanProgress = 1
            scanMessage = "Found \(backups.count) backup repositories"
            return backups
        }

        /// Validate if a seed can decrypt the backup in the given repository
        public func validateSeedForRepository(
            seed: String,
            repository: BackupRepository,
            token: String
        ) async throws -> Bool {
            scanMessage = "Validating seed..."

            let api = GitHubAPI(token: token, username: repository.owner)
            let file = try await api.getFileContents(owner: repository.owner, repo: repository.name,
                                                     path: markerFileName, token: token)
            guard let content = file["content"] as? String,
                  let data = Data(base64Encoded: content.replacingOccurrences(of: "\n", with: "")) else {
                throw DetectionError.invalidResponse
            }
            // A network failure must not disambiguate two backups by accident.
            return await Task.detached {
                guard let codec = try? BackupCodec(seed: seed),
                      let marker = try? BackupMarkerFile.from(data: codec.open(data)) else { return false }
                return marker.version == SyncFormatVersion.manifest &&
                    marker.encryption.algorithm == "AES-256-GCM" && marker.encryption.keyDerivation == "BIP39"
            }.value
        }

        private func fetchBackupDetails(repo: GitHubRepository, token: String) async throws -> BackupRepository? {
            let api = GitHubAPI(token: token, username: repo.owner.login)
            do {
                _ = try await api.getFileContents(owner: repo.owner.login, repo: repo.name,
                                                  path: markerFileName, token: token)
            } catch GitHubAPIError.httpError(statusCode: 404) {
                return nil
            }
            for path in ["metadata.json", "manifest.json"] {
                let file: [String: Any]
                do {
                    file = try await api.getFileContents(owner: repo.owner.login, repo: repo.name, path: path, token: token)
                } catch GitHubAPIError.httpError(statusCode: 404) {
                    continue
                }
                guard let content = file["content"] as? String,
                      let data = Data(base64Encoded: content.replacingOccurrences(of: "\n", with: "")),
                      let metadata = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      metadata["version"] as? String == SyncFormatVersion.manifest,
                      let count = metadata["noteCount"] as? Int, count >= 0 else {
                    throw DetectionError.invalidResponse
                }
                let lastSync = (metadata["syncDate"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
                return BackupRepository(
                    id: repo.fullName, name: repo.name, owner: repo.owner.login,
                    createdAt: repo.createdAt, lastSync: lastSync ?? repo.updatedAt,
                    notesCount: count, hasMarkerFile: true, size: Int64(repo.size * 1024), isPrivate: repo.isPrivate
                )
            }
            throw DetectionError.invalidResponse
        }
    }

    struct GitHubRepository: Codable {
        let id: Int
        let name: String
        let fullName: String
        let owner: GitHubOwner
        let isPrivate: Bool
        let description: String?
        let createdAt: Date
        let updatedAt: Date
        let size: Int // in KB
        let defaultBranch: String

        enum CodingKeys: String, CodingKey {
            case id, name, owner, description, size
            case fullName = "full_name"
            case isPrivate = "private"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
            case defaultBranch = "default_branch"
        }
    }

    struct GitHubOwner: Codable {
        let login: String
        let id: Int
    }

#endif
