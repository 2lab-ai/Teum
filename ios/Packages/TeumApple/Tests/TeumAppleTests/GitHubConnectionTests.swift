import Foundation
@testable import TeumApple
import TeumCore
import Testing

struct GitHubConnectionTests {
    private typealias Keys = BackupConfig.KeychainKeys
    private typealias Settings = BackupConfig.UserDefaultsKeys

    private final class MemoryKeychain: KeychainServiceProtocol {
        var items = [String: String]()
        var locked = false
        func load(forKey key: String) -> String? { locked ? nil : items[key] }
        func save(_ value: String, forKey key: String) { if !locked { items[key] = value } }
        func delete(forKey key: String) { if !locked { items[key] = nil } }
    }

    private func withStore(_ exercise: (GitHubConnectionStore, MemoryKeychain, UserDefaults, GitHubConnection) throws -> Void) throws {
        let keychain = MemoryKeychain()
        let suite = "GitHubConnectionTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = GitHubConnectionStore(keychain: keychain, defaults: defaults)
        let seed = try BackupCodec.generateSeed()
        let connection = try #require(GitHubConnection(owner: "tester", repo: "mono-backup-123abc",
                                                       token: "synthetic_only", seed: seed))
        try exercise(store, keychain, defaults, connection)
    }

    @Test func reuseAndDisconnect() throws {
        try withStore { store, keychain, defaults, connection in
            try store.save(connection)
            #expect(Array(keychain.items.keys) == [Keys.githubConnection])
            #expect(defaults.object(forKey: Settings.githubRepoName) == nil)
            #expect(defaults.object(forKey: Settings.githubUsername) == nil)
            let relaunched = GitHubConnectionStore(keychain: keychain, defaults: defaults)
            let restored = try #require(relaunched.load())
            #expect(restored.repo == connection.repo)
            #expect(restored.owner == connection.owner)
            #expect(restored.seed == connection.seed)
            #expect(restored.token == connection.token)
            relaunched.disconnect()
            #expect(store.load() == nil)
            #expect(keychain.items.isEmpty)
        }
    }

    @Test func lockedKeychainCannotEnableOrUndoDisconnect() throws {
        try withStore { store, keychain, defaults, connection in
            keychain.locked = true
            #expect(throws: GitHubConnectionStore.Failure.self) { try store.save(connection) }
            #expect(!defaults.bool(forKey: Settings.githubSyncEnabled))
            keychain.locked = false
            try store.save(connection)
            keychain.locked = true
            #expect(store.load() == nil)
            store.disconnect()
            keychain.locked = false
            #expect(store.load() == nil)
        }
    }

    @Test func onlyCompleteEnabledSettingsMigrate() throws {
        try withStore { store, keychain, defaults, connection in
            defaults.set(connection.owner, forKey: Settings.githubUsername)
            defaults.set(connection.repo, forKey: Settings.githubRepoName)
            keychain.items[Keys.githubToken] = connection.token
            keychain.items[Keys.githubSyncSeed] = connection.seed
            #expect(store.load() == nil)
            defaults.set(true, forKey: Settings.githubSyncEnabled)
            keychain.items[Keys.githubSyncSeed] = "incomplete"
            #expect(store.load() == nil)
            keychain.items[Keys.githubSyncSeed] = connection.seed
            #expect(store.load()?.repo == connection.repo)
            #expect(Array(keychain.items.keys) == [Keys.githubConnection])
            keychain.items[Keys.githubConnection] = "{}"
            #expect(store.load() == nil)
        }
    }

    @Test func missingRepositoryOffersDiscoveryWithoutEnablingSync() throws {
        try withStore { store, keychain, defaults, connection in
            defaults.set(connection.owner, forKey: Settings.githubUsername)
            keychain.items[Keys.githubToken] = connection.token
            keychain.items[Keys.githubSyncSeed] = connection.seed
            #expect(store.recoveryCandidate() == nil)
            defaults.set(true, forKey: Settings.githubSyncEnabled)
            #expect(store.load() == nil)
            #expect(store.recoveryCandidate()?.owner == connection.owner)
            keychain.items[Keys.githubConnection] = "{}"
            #expect(store.recoveryCandidate() == nil)
            store.disconnect()
            #expect(store.recoveryCandidate() == nil)
        }
    }

    @Test func rustDeviceLinkRoundtrip() throws {
        try withStore { _, _, _, connection in
            let link = try connection.createLink()
            let packet = String(decoding: link.packet, as: UTF8.self)
            #expect(!packet.contains(connection.seed))
            #expect(!packet.contains(connection.token))
            #expect(!packet.contains(link.code))
            #expect(link.expires.timeIntervalSinceNow > 0)
            #expect(link.expires.timeIntervalSinceNow <= 601)
            let opened = try GitHubConnection.openLink(packet: link.packet, code: link.code.lowercased())
            #expect(opened.owner == connection.owner)
            #expect(opened.repo == connection.repo)
            #expect(opened.seed == connection.seed)
            #expect(opened.token == connection.token)
            let wrongCode = try connection.createLink().code
            #expect(throws: (any Error).self) { try GitHubConnection.openLink(packet: link.packet, code: wrongCode) }
            var modified = link.packet
            modified[0] = modified[0] == 65 ? 66 : 65
            #expect(throws: (any Error).self) { try GitHubConnection.openLink(packet: modified, code: link.code) }
        }
    }

    @Test func rejectUnrelatedRepositoryOrMalformedCredentials() throws {
        let seed = try BackupCodec.generateSeed()
        #expect(GitHubConnection(owner: "a/b", repo: "mono-backup-abc", token: "fake", seed: seed) == nil)
        #expect(GitHubConnection(owner: "a", repo: "other-project", token: "fake", seed: seed) == nil)
        #expect(GitHubConnection(owner: "a", repo: "mono-backup-abc../x", token: "fake", seed: seed) == nil)
        #expect(GitHubConnection(owner: "a", repo: "mono-backup-abc", token: "fake\r\nvalue", seed: seed) == nil)
        #expect(GitHubConnection(owner: "a", repo: "mono-backup-abc", token: "fake", seed: "bad") == nil)
    }
}
