#if os(iOS) && !EXTENSION
import Foundation
import TeumCore

extension GitHubSyncService {
    public func initiateRestoration(from repository: GitHubBackupDetector.BackupRepository, token: String) async {
        do {
            guard let seed = stateManager.encryptionSeed else { throw GitHubRevision.Failure.invalidBackup }
            try await connectToBackup(owner: repository.owner, repo: repository.name, token: token, seed: seed)
            showSuccess("Notes synchronized successfully.")
        } catch { showError(error.localizedDescription) }
    }

    public func connectToBackup(owner: String, repo: String, token: String, seed: String) async throws {
        try await establish(owner: owner, repo: repo, token: token, seed: seed, create: false)
    }

    /// Both first-time pairing and reconnect merge into the existing book. Never
    /// enable the scheduler or persist credentials before the first verified pass.
    func establish(owner: String?, repo: String, token: String, seed: String, create: Bool) async throws {
        guard !stateManager.isSyncing, !stateManager.isGitHubSyncEnabled,
              let phrase = BackupCodec.validatedSeed(seed) else { throw GitHubRevision.Failure.invalidBackup }
        stateManager.isSyncing = true
        defer { stateManager.isSyncing = false }
        let session = generation
        let api = GitHubAPI(token: token, username: owner)
        let user = try await api.getCurrentUser(token: token)
        guard let login = user["login"] as? String,
              owner == nil || owner?.lowercased() == login.lowercased(),
              session == generation else { throw GitHubRevision.Failure.invalidRepository }
        if create {
            try await repositoryManager.createRepository(name: repo, token: token)
        }
        guard session == generation else { throw CancellationError() }
        let result = try await runPass(api: api, owner: login, repo: repo, token: token, seed: phrase, creating: create)
        guard session == generation else { throw CancellationError() }
        stateManager.githubUsername = login
        stateManager.githubToken = token
        stateManager.repoName = repo
        stateManager.encryptionSeed = phrase
        try stateManager.activateConnection()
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
        defer { stateManager.isSyncing = false }
        do {
            let api = GitHubAPI(token: token, username: owner)
            if automatic, syncQueueManager.getAllItems().isEmpty,
               try await GitHubSyncCoordinator.unchanged(api: api, owner: owner, repo: repo, token: token) {
                return
            }
            guard session == generation, !Task.isCancelled else { throw CancellationError() }
            let result = try await runPass(api: api, owner: owner, repo: repo, token: token, seed: seed, creating: false)
            guard session == generation else { throw CancellationError() }
            recordSuccess(result)
        } catch {
            if session == generation, !Task.isCancelled {
                stateManager.errorMessage = error.localizedDescription
                MonoLogger.sync.warning("GitHub synchronization deferred: \(error.localizedDescription)")
            }
            throw error
        }
    }

    private func runPass(api: GitHubAPI, owner: String, repo: String, token: String, seed: String,
                         creating: Bool) async throws -> (count: Int, conflicts: Int) {
        let session = generation
        let submitted = Set(syncQueueManager.getAllItems().map(\.id))
        let coordinator = GitHubSyncCoordinator(notes: dayNoteManager, audio: audioMetadata, media: mediaService, api: api)
        let result = try await coordinator.synchronize(owner: owner, repo: repo, token: token, seed: seed, creating: creating) {
            self.generation == session
        }
        // A notification arriving during the network pass belongs to a future snapshot.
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
