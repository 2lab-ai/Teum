#if !EXTENSION
import Foundation
import TeumCore

/// Discovery is read-only. A candidate is never a connection until its encrypted
/// marker and complete snapshot have passed verification in the sync engine.
public struct GitHubBackupDetector {
    public struct BackupRepository: Identifiable, Sendable {
        public let id: String
        public let name: String
        public let owner: String
        public let createdAt: Date
        public let lastSync: Date?
        public let notesCount: Int
        public let hasMarkerFile: Bool
        public let size: Int64
        public let isPrivate: Bool
    }

    public struct Account: Sendable {
        public let login: String
        public let repositories: [BackupRepository]
        /// Show inaccessible candidates separately. Never mistake a partial
        /// scan for an account with no previous backup.
        public let unavailable: [String]
    }

    private let api: GitHubAPI
    public init(client: HTTPClient = URLSessionHTTPClient()) {
        api = GitHubAPI(token: nil, client: client)
    }

    static func verifyAccount(api: GitHubAPI, token: String, expectedOwner: String? = nil) async throws -> String {
        guard !token.isEmpty, token.utf8.count <= 1024,
              token.utf8.allSatisfy({ (33...126).contains($0) }) else { throw GitHubAPIError.missingCredentials }
        let user = try await api.getCurrentUser(token: token)
        guard let login = user["login"] as? String,
              login.range(of: "^[a-zA-Z0-9-]{1,39}$", options: .regularExpression) != nil,
              expectedOwner == nil || expectedOwner?.lowercased() == login.lowercased()
        else { throw GitHubRevision.Failure.invalidRepository }
        return login
    }

    public func discover(token: String) async throws -> Account {
        let login = try await Self.verifyAccount(api: api, token: token)
        let rows = try await api.listAllUserRepositories(token: token, perPage: 100)
        var found = [BackupRepository]()
        var unavailable = [String]()
        var seen = Set<String>()
        for row in rows {
            try Task.checkCancellation()
            guard let name = row["name"] as? String,
                  name.utf8.count <= 100,
                  name.range(of: "^mono-backup-[a-zA-Z0-9_.-]+$", options: .regularExpression) != nil,
                  row["private"] as? Bool == true,
                  let owner = row["owner"] as? [String: Any],
                  (owner["login"] as? String)?.lowercased() == login.lowercased(),
                  seen.insert(name.lowercased()).inserted else { continue }
            do {
                guard row["archived"] as? Bool != true, row["disabled"] as? Bool != true,
                      (row["permissions"] as? [String: Any])?["push"] as? Bool != false
                else { throw GitHubRevision.Failure.invalidRepository }
                let marker = try await api.getFileContents(owner: login, repo: name,
                    path: BackupConfig.FilePaths.markerFile, token: token)
                guard let bytes = Self.decode(marker), !bytes.isEmpty else { throw GitHubAPIError.invalidResponse }
                let metadata = try await metadata(owner: login, repo: name, token: token)
                let date = ISO8601DateFormatter()
                let created = (row["created_at"] as? String).flatMap(date.date(from:)) ?? .distantPast
                let latest = (metadata["syncDate"] as? String).flatMap(date.date(from:))
                    ?? (row["updated_at"] as? String).flatMap(date.date(from:))
                found.append(.init(id: login + "/" + name, name: name, owner: login,
                    createdAt: created, lastSync: latest, notesCount: metadata["noteCount"] as? Int ?? 0,
                    hasMarkerFile: true, size: (row["size"] as? Int64 ?? 0) * 1024, isPrivate: true))
            } catch GitHubAPIError.httpError(statusCode: 401) {
                throw GitHubAPIError.httpError(statusCode: 401)
            } catch GitHubAPIError.httpError(statusCode: 429) {
                throw GitHubAPIError.httpError(statusCode: 429)
            } catch is URLError {
                try Task.checkCancellation()
                throw URLError(.networkConnectionLost)
            } catch {
                try Task.checkCancellation()
                unavailable.append(name)
            }
        }
        try Task.checkCancellation()
        found.sort { ($0.lastSync ?? $0.createdAt) > ($1.lastSync ?? $1.createdAt) }
        return Account(login: login, repositories: found, unavailable: unavailable.sorted())
    }

    private func metadata(owner: String, repo: String, token: String) async throws -> [String: Any] {
        for path in ["metadata.json", "manifest.json"] {
            do {
                let file = try await api.getFileContents(owner: owner, repo: repo, path: path, token: token)
                guard let data = Self.decode(file),
                      let item = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      item["version"] as? String == SyncFormatVersion.manifest,
                      let count = item["noteCount"] as? Int, count >= 0
                else { throw GitHubAPIError.invalidResponse }
                return item
            } catch GitHubAPIError.httpError(statusCode: 404) { continue }
        }
        throw GitHubAPIError.invalidResponse
    }

    private static func decode(_ file: [String: Any]) -> Data? {
        guard let value = file["content"] as? String else { return nil }
        return Data(base64Encoded: value.components(separatedBy: .whitespacesAndNewlines).joined())
    }

    public func validateSeedForRepository(seed: String, repository: BackupRepository, token: String) async throws -> Bool {
        let file = try await api.getFileContents(owner: repository.owner, repo: repository.name,
            path: BackupConfig.FilePaths.markerFile, token: token)
        guard let data = Self.decode(file) else { throw GitHubAPIError.invalidResponse }
        return await Task.detached {
            guard let codec = try? BackupCodec(seed: seed),
                  let marker = try? BackupMarkerFile.from(data: codec.open(data)) else { return false }
            return marker.version == SyncFormatVersion.manifest &&
                marker.encryption.algorithm == "AES-256-GCM" && marker.encryption.keyDerivation == "BIP39"
        }.value
    }
}
#endif
