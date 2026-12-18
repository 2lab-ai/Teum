import Foundation
import TeumCore

/// Write only after a successful, verified sync. A single Keychain item prevents
/// mixing an old repo with new credentials when onboarding is interrupted.
struct GitHubConnectionStore {
    private let keychain: KeychainServiceProtocol
    private let defaults: UserDefaults
    private typealias Keys = BackupConfig.KeychainKeys
    private typealias Settings = BackupConfig.UserDefaultsKeys

    init(keychain: KeychainServiceProtocol, defaults: UserDefaults = .standard) {
        self.keychain = keychain
        self.defaults = defaults
    }

    enum Failure: Error {
        case incompleteConnection
        case keychainUnavailable
    }

    func save(_ connection: GitHubConnection) throws {
        let bytes = try JSONEncoder().encode([
            "token": connection.token, "seed": connection.seed,
            "owner": connection.owner, "repo": connection.repo,
        ])
        let value = String(decoding: bytes, as: UTF8.self)
        keychain.save(value, forKey: Keys.githubConnection)
        guard keychain.load(forKey: Keys.githubConnection) == value else { throw Failure.keychainUnavailable }
        defaults.set(true, forKey: Settings.githubSyncEnabled)
        clearSeparateKeys()
    }

    func load() -> GitHubConnection? {
        // An explicit disconnect also prevents reactivation if Keychain was locked during deletion.
        guard defaults.bool(forKey: Settings.githubSyncEnabled) else { return nil }
        if let value = keychain.load(forKey: Keys.githubConnection) {
            guard let fields = try? JSONDecoder().decode([String: String].self, from: Data(value.utf8)),
                  let owner = fields["owner"], let repo = fields["repo"],
                  let token = fields["token"], let seed = fields["seed"] else { return nil }
            return GitHubConnection(owner: owner, repo: repo, token: token, seed: seed)
        }

        // Migrate an existing enabled setup only. Keep all old keys if writing fails.
        guard let owner = defaults.string(forKey: Settings.githubUsername),
              let repo = defaults.string(forKey: Settings.githubRepoName),
              let token = keychain.load(forKey: Keys.githubToken),
              let seed = keychain.load(forKey: Keys.githubSyncSeed),
              let connection = GitHubConnection(owner: owner, repo: repo, token: token, seed: seed) else { return nil }
        try? save(connection)
        return connection
    }

    // Older setups sometimes persisted the token and phrase without a repo name.
    // Only offer discovery to a user who enabled sync. Never start the scheduler
    // from these partial credentials or bypass a malformed current record.
    func recoveryCandidate() -> (owner: String, token: String, seed: String)? {
        guard defaults.bool(forKey: Settings.githubSyncEnabled),
              defaults.string(forKey: Settings.githubRepoName)?.isEmpty != false,
              keychain.load(forKey: Keys.githubConnection) == nil,
              let owner = defaults.string(forKey: Settings.githubUsername), !owner.isEmpty,
              let token = keychain.load(forKey: Keys.githubToken), !token.isEmpty,
              let phrase = keychain.load(forKey: Keys.githubSyncSeed),
              let seed = BackupCodec.validatedSeed(phrase) else { return nil }
        return (owner, token, seed)
    }

    func disconnect() {
        defaults.set(false, forKey: Settings.githubSyncEnabled)
        keychain.delete(forKey: Keys.githubConnection)
        clearSeparateKeys()
    }

    private func clearSeparateKeys() {
        keychain.delete(forKey: Keys.githubToken)
        keychain.delete(forKey: Keys.githubSyncSeed)
        defaults.removeObject(forKey: Settings.githubUsername)
        defaults.removeObject(forKey: Settings.githubRepoName)
    }
}
