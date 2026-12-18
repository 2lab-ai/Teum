#if os(iOS) && !EXTENSION
import Foundation
import TeumCore

extension GitHubSyncService {
    public func connectToBackup(owner: String, repo: String, token: String, seed: String) async throws {
        try await establish(owner: owner, repo: repo, token: token, seed: seed, create: false)
    }

    public func createBackup(owner: String, repo: String, token: String, seed: String) async throws {
        try await establish(owner: owner, repo: repo, token: token, seed: seed, create: true)
    }

    public func replaceToken(_ token: String) async throws {
        guard let owner = stateManager.githubUsername, let repo = stateManager.repoName,
              let seed = stateManager.encryptionSeed, stateManager.isGitHubSyncEnabled else {
            throw GitHubRevision.Failure.invalidRepository
        }
        try await establish(owner: owner, repo: repo, token: token, seed: seed, create: false, renewing: true)
    }

    /// Only publish credentials after verifying the account, snapshot and first merge.
    /// Reauthorization must re-open exactly the active repository with its existing key.
    private func establish(owner: String, repo: String, token: String, seed: String,
                           create: Bool, renewing: Bool = false) async throws {
        guard !stateManager.isSyncing, stateManager.isGitHubSyncEnabled == renewing,
              renewing || stateManager.hasGithubSyncFeature,
              let connection = GitHubConnection(owner: owner, repo: repo, token: token, seed: seed)
        else { throw GitHubRevision.Failure.invalidBackup }
        let session = generation
        stateManager.isSyncing = true
        defer { stateManager.isSyncing = false }
        let api = GitHubAPI(token: token, username: owner)
        let login = try await GitHubBackupDetector.verifyAccount(api: api, token: token, expectedOwner: owner)
        try Task.checkCancellation()
        guard session == generation else { throw CancellationError() }
        let destination = login.lowercased() + "/" + repo.lowercased()
        var initializing = create
        if create {
            // A retry in this sheet may resume only the repository this session created.
            // Never interpret an arbitrary 404 or name collision as permission to initialize.
            if pendingCreation != destination {
                let info = try await api.createRepository(name: repo, isPrivate: true, token: token,
                                                          description: "Encrypted Teum notes")
                guard info["private"] as? Bool == true,
                      (info["full_name"] as? String)?.lowercased() == destination
                else { throw GitHubRevision.Failure.invalidRepository }
                pendingCreation = destination
            }
            for attempt in 0...3 {
                try Task.checkCancellation()
                guard session == generation else { throw CancellationError() }
                do {
                    let snapshot = try await GitHubRevision(api: api, owner: login, repo: repo, token: token)
                    initializing = snapshot.files[BackupConfig.FilePaths.markerFile] == nil
                    break
                } catch GitHubAPIError.httpError(let status) where [404, 409].contains(status) && attempt < 3 {
                    try await Task.sleep(nanoseconds: 500_000_000 << attempt)
                }
            }
        }
        try Task.checkCancellation()
        guard session == generation else { throw CancellationError() }
        let result = try await runPass(api: api, owner: owner, repo: repo, token: token,
                                       seed: connection.seed, creating: initializing)
        try Task.checkCancellation()
        guard session == generation else { throw CancellationError() }
        try stateManager.activateConnection(connection)
        pendingCreation = nil
        recordSuccess(result)
        setupSyncCoordinatorIfNeeded()
    }

    func synchronizeConnected(automatic: Bool = false) async throws {
        guard hasSyncCredentials, !stateManager.isSyncing,
              let owner = stateManager.githubUsername, let repo = stateManager.repoName,
              let token = stateManager.githubToken, let seed = stateManager.encryptionSeed
        else { throw GitHubRevision.Failure.changed }
        let session = generation
        stateManager.isSyncing = true
        defer { if session == generation, stateManager.isSyncing { stateManager.isSyncing = false } }
        do {
            let api = GitHubAPI(token: token, username: owner)
            if automatic, syncQueueManager.queueCount == 0 {
                let coordinator = GitHubSyncCoordinator(notes: dayNoteManager, audio: audioMetadata,
                                                        media: mediaService, api: api)
                // Widgets, transcription and caption edits need not pass through
                // the note queue. A matching Git head alone cannot skip them.
                if try coordinator.isLocallyCurrent(owner: owner, repo: repo),
                   try await GitHubSyncCoordinator.unchanged(api: api, owner: owner, repo: repo, token: token) {
                    guard session == generation, !Task.isCancelled else { throw CancellationError() }
                    stateManager.errorMessage = ""
                    stateManager.showingError = false
                    return
                }
            }
            guard session == generation, !Task.isCancelled else { throw CancellationError() }
            // One immediate re-read resolves races with a local save or a push
            // from another device. Never replay a stale diff or force the ref.
            for attempt in 0...1 {
                do {
                    let result = try await runPass(api: api, owner: owner, repo: repo, token: token, seed: seed, creating: false)
                    guard session == generation, !Task.isCancelled else { throw CancellationError() }
                    recordSuccess(result)
                    return
                } catch GitHubRevision.Failure.changed where attempt == 0 {
                    guard session == generation, !Task.isCancelled else { throw CancellationError() }
                } catch GitHubAPIError.httpError(statusCode: 409) where attempt == 0 {
                    guard session == generation, !Task.isCancelled else { throw CancellationError() }
                }
            }
        } catch {
            if session == generation, !Task.isCancelled, !(error is CancellationError) {
                stateManager.errorMessage = error.localizedDescription
                MonoLogger.sync.warning("GitHub synchronization deferred: \(error.localizedDescription)")
            }
            throw error
        }
    }

    private func runPass(api: GitHubAPI, owner: String, repo: String, token: String, seed: String,
                         creating: Bool) async throws -> (count: Int, conflicts: Int) {
        let session = generation
        let connected = stateManager.isGitHubSyncEnabled
        let originalToken = stateManager.githubToken
        let submitted = Set(syncQueueManager.getAllItems().map(\.id))
        let coordinator = GitHubSyncCoordinator(notes: dayNoteManager, audio: audioMetadata, media: mediaService, api: api)
        let result = try await coordinator.synchronize(owner: owner, repo: repo, token: token, seed: seed, creating: creating) {
            guard self.generation == session, self.stateManager.isGitHubSyncEnabled == connected else { return false }
            // During initial pairing these values are intentionally unpublished.
            return !connected || (self.stateManager.githubUsername == owner && self.stateManager.repoName == repo &&
                self.stateManager.githubToken == originalToken && self.stateManager.encryptionSeed == seed)
        }
        guard session == generation, !Task.isCancelled else { throw CancellationError() }
        // Each save gets a fresh token, even for a note in this exact request.
        if !submitted.isEmpty { syncQueueManager.removeItems(withIds: submitted) }
        return result
    }

    private func recordSuccess(_ result: (count: Int, conflicts: Int)) {
        stateManager.syncedNotesCount = result.count
        stateManager.lastSyncDate = Date()
        stateManager.errorMessage = ""
        stateManager.showingError = false
        if result.conflicts > 0 {
            showSuccess("Saved both versions of \(result.conflicts) conflicting notes.")
        }
    }
}
#endif
