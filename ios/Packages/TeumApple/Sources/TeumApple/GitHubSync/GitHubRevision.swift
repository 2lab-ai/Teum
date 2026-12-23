import Foundation

/// All reads use immutable blob IDs. The commit has exactly the verified head as its
/// parent, so a concurrent writer wins and the next cycle can merge its changes.
struct GitHubRevision {
    enum Failure: LocalizedError {
        case invalidRepository, incompleteTree, invalidBackup, invalidAttachment, changed

        var errorDescription: String? {
            switch self {
            case .invalidRepository: LanguageService.shared.localizedString(for: "A private Teum repository owned by this account is required.")
            case .incompleteTree: LanguageService.shared.localizedString(for: "GitHub returned an incomplete backup tree.")
            case .invalidBackup: LanguageService.shared.localizedString(for: "The backup is damaged, unsupported or cannot be verified.")
            case .invalidAttachment: LanguageService.shared.localizedString(for: "An attachment could not be verified. Sync will retry.")
            case .changed: LanguageService.shared.localizedString(for: "Notes or the connection changed during sync. Please retry.")
            }
        }
    }

    let api: GitHubAPI
    let owner: String
    let repo: String
    let token: String
    let ref: String
    let head: String
    let tree: String
    let files: [String: String]
    private var changes = [String: Any]()

    init(api: GitHubAPI, owner: String, repo: String, token: String) async throws {
        guard owner.range(of: "^[A-Za-z0-9-]+$", options: .regularExpression) != nil,
              repo.range(of: "^mono-backup-[A-Za-z0-9_.-]+$", options: .regularExpression) != nil
        else { throw Failure.invalidRepository }
        let info = try await api.getRepositoryInfo(owner: owner, repo: repo, token: token)
        guard info["private"] as? Bool == true,
              info["archived"] as? Bool != true, info["disabled"] as? Bool != true,
              (info["permissions"] as? [String: Any])?["push"] as? Bool != false,
              let fullName = info["full_name"] as? String, fullName.lowercased() == "\(owner)/\(repo)".lowercased(),
              let branch = info["default_branch"] as? String,
              branch.range(of: "^[A-Za-z0-9_.-]+$", options: .regularExpression) != nil
        else { throw Failure.invalidRepository }
        self.api = api
        self.owner = owner
        self.repo = repo
        self.token = token
        ref = "heads/\(branch)"
        let reference = try await api.getReference(owner: owner, repo: repo, ref: ref, token: token)
        head = try Self.sha(reference["object"] as? [String: Any])
        let commit = try await api.getCommit(owner: owner, repo: repo, sha: head, token: token)
        tree = try Self.sha(commit["tree"] as? [String: Any])
        let listing = try await api.getRepositoryTree(owner: owner, repo: repo, sha: tree, token: token)
        guard listing["truncated"] as? Bool == false,
              let items = listing["tree"] as? [[String: Any]] else { throw Failure.incompleteTree }
        var paths = [String: String]()
        for item in items {
            guard let path = item["path"] as? String, let type = item["type"] as? String else { throw Failure.incompleteTree }
            if type == "tree" { continue }
            guard type == "blob", paths[path] == nil else { throw Failure.incompleteTree }
            paths[path] = try Self.sha(item)
        }
        files = paths
    }

    private static func sha(_ entry: [String: Any]?) throws -> String {
        guard let value = entry?["sha"] as? String,
              value.range(of: "^[a-f0-9]{40,64}$", options: .regularExpression) != nil else { throw Failure.incompleteTree }
        return value
    }

    func data(_ path: String) async throws -> Data {
        try Task.checkCancellation()
        guard let sha = files[path],
              let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/git/blobs/\(sha)")
        else { throw Failure.invalidBackup }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.raw+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await api.client.send(request)
        guard response.statusCode == 200 else { throw GitHubAPIError.httpError(statusCode: response.statusCode) }
        guard data.count <= 100_000_060 else { throw Failure.invalidBackup }
        return data
    }

    @discardableResult
    mutating func put(_ path: String, _ bytes: Data) async throws -> String {
        try Task.checkCancellation()
        if let sha = changes[path] as? String { return sha }
        let blob = try await api.createBlob(owner: owner, repo: repo, content: bytes.base64EncodedString(), token: token)
        let sha = try Self.sha(blob)
        changes[path] = sha
        return sha
    }

    mutating func remove(_ path: String) {
        if files[path] != nil { changes[path] = NSNull() }
    }

    func verifyHead() async throws {
        let reference = try await api.getReference(owner: owner, repo: repo, ref: ref, token: token)
        guard try Self.sha(reference["object"] as? [String: Any]) == head else { throw Failure.changed }
    }

    @MainActor
    func commit(stillConnected: () -> Bool) async throws -> String {
        guard !changes.isEmpty else { return head }
        try Task.checkCancellation()
        let diff: [[String: Any]] = changes.map { path, value in
            ["type": "blob", "mode": "100644", "path": path, "sha": value]
        }
        let next = try await api.createTree(owner: owner, repo: repo, baseTree: tree, tree: diff, token: token)
        let commit = try await api.createCommit(
            owner: owner, repo: repo, message: "Teum sync", tree: Self.sha(next), parents: [head], token: token
        )
        let sha = try Self.sha(commit)
        try Task.checkCancellation()
        guard stillConnected() else { throw Failure.changed }
        _ = try await api.updateReference(owner: owner, repo: repo, ref: ref, sha: sha, force: false, token: token)
        return sha
    }
}
