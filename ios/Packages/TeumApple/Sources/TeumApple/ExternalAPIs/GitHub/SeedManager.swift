import Foundation
import TeumCore

/// Manages BIP-39 seed generation, validation, and restoration
public final class SeedManager: SeedManagerProtocol {
    private let api: GitHubAPI
    private let keychain: KeychainServiceProtocol

    // Static dispatch queue for thread-safe migration
    private static let migrationQueue = DispatchQueue(label: "com.mono.seedmanager.migration", attributes: .concurrent)
    private static var hasMigrated = false
    private static let migrationLock = NSLock()

    public init(keychain: KeychainServiceProtocol = KeychainService.shared) {
        api = GitHubAPI()
        self.keychain = keychain

        // Perform migration from UserDefaults to Keychain if needed
        // Use synchronization to prevent race conditions during concurrent access
        performSafeMigration()
    }

    private func performSafeMigration() {
        Self.migrationLock.lock()
        defer { Self.migrationLock.unlock() }

        // Only migrate once per app session
        guard !Self.hasMigrated else { return }

        migrateFromUserDefaultsIfNeeded()
        Self.hasMigrated = true
    }

    public func generateNewSeed() -> String {
        do {
            return try BackupCodec.generateSeed()
        } catch {
            MonoLogger.app.error("Seed generation failed: \(error.localizedDescription)")
            return ""
        }
    }

    public func validateSeed(_ seed: String) -> Bool {
        BackupCodec.validatedSeed(seed) != nil
    }

    public func restoreFromSeed(_ seed: String, token: String) async throws -> SeedRestoreResult {
        // Validate seed format
        guard let normalized = BackupCodec.validatedSeed(seed) else {
            throw SeedManagerError.invalidSeedFormat
        }

        // Setup encryptor with the provided seed (AES-only)
        let seedWords = normalized.split(separator: " ").map(String.init)
        let encryptionAdapter = try EncryptionAdapter(seedWords: seedWords)

        // Get user information
        let userInfo = try await api.getCurrentUser(token: token)
        guard let username = userInfo["login"] as? String else {
            throw SeedManagerError.failedToGetUsername
        }

        // Find backup repository
        let repoName = try await findBackupRepository(username: username, token: token)

        // Download and decrypt backup
        let backup = try await downloadAndDecryptBackup(
            username: username,
            repoName: repoName,
            token: token,
            encryptionAdapter: encryptionAdapter
        )

        // For validation, we just need to check if backup can be decrypted and parsed
        // The actual parsing will be done by the App layer's SyncDataFormatter
        // Here we do a basic validation that the data is valid JSON
        do {
            let jsonObject = try JSONSerialization.jsonObject(with: backup, options: [])
            guard let dict = jsonObject as? [String: Any] else {
                throw SeedManagerError.failedToParseBackup
            }

            // Basic structure validation
            let hasNotes = dict["notes"] != nil || dict["dayNotes"] != nil
            let hasAudioContent = dict["audioRecordings"] != nil

            // Return a minimal result for validation purposes
            // The actual notes will be parsed by the App layer
            return SeedRestoreResult(
                notes: [], // Empty array - actual parsing done by App layer
                repoName: repoName,
                username: username,
                hasAudioContent: hasAudioContent
            )
        } catch {
            throw SeedManagerError.failedToParseBackup
        }
    }

    private func findBackupRepository(username: String, token: String) async throws -> String {
        // Try known repository name patterns
        let possibleRepoNames = BackupConfig.Repository.possibleRepoNames

        for repoName in possibleRepoNames {
            do {
                _ = try await api.getFileContents(
                    owner: username,
                    repo: repoName,
                    path: BackupConfig.FilePaths.primaryBackupFile,
                    token: token
                )
                return repoName
            } catch {
                // Continue to next repository name
                continue
            }
        }

        // Try searching for repos with "mono" in the name
        // For now, use default if not found
        return BackupConfig.Repository.primaryRepoName
    }

    private func downloadAndDecryptBackup(
        username: String,
        repoName: String,
        token: String,
        encryptionAdapter: EncryptionAdapter
    ) async throws -> Data {
        // Only accept canonical primary backup file
        let path = BackupConfig.FilePaths.primaryBackupFile
        let fileContents = try await api.getFileContents(
            owner: username,
            repo: repoName,
            path: path,
            token: token
        )

        guard let content = fileContents["content"] as? String else {
            throw SeedManagerError.failedToReadBackup
        }

        // Decode base64 content
        let cleanContent = content.replacingOccurrences(of: "\n", with: "")
        guard let encryptedData = Data(base64Encoded: cleanContent) else {
            throw SeedManagerError.failedToDecodeBackup
        }

        // Decrypt the data (AES-256-GCM via EncryptionAdapter)
        return encryptionAdapter.decrypt(encryptedData)
    }

    // MARK: - Seed Storage Management

    /// Stores a seed securely in the Keychain (thread-safe)
    public func storeSeed(_ seed: String) throws {
        guard let normalized = BackupCodec.validatedSeed(seed) else {
            throw SeedManagerError.invalidSeedFormat
        }

        Self.migrationQueue.sync(flags: .barrier) {
            keychain.save(normalized, forKey: BackupConfig.KeychainKeys.githubSyncSeed)
        }

        // Clean up any legacy UserDefaults entry
        cleanupLegacyUserDefaultsEntry()
    }

    /// Retrieves the stored seed from Keychain (thread-safe)
    public func retrieveStoredSeed() -> String? {
        Self.migrationQueue.sync {
            keychain.load(forKey: BackupConfig.KeychainKeys.githubSyncSeed)
        }
    }

    /// Deletes the stored seed from Keychain (thread-safe)
    public func deleteSeed() {
        Self.migrationQueue.sync(flags: .barrier) {
            keychain.delete(forKey: BackupConfig.KeychainKeys.githubSyncSeed)
        }

        // Also clean up any legacy UserDefaults entry
        cleanupLegacyUserDefaultsEntry()
    }

    /// Checks if a seed is currently stored (thread-safe)
    public func hasSeed() -> Bool {
        retrieveStoredSeed() != nil
    }

    // MARK: - Migration

    /// Migrates seed from UserDefaults to Keychain if needed (thread-safe)
    private func migrateFromUserDefaultsIfNeeded() {
        // This method is already called within a lock from performSafeMigration
        // Check common UserDefaults keys that might have been used for seed storage
        let possibleKeys = [
            "encryption_seed",
            BackupConfig.KeychainKeys.githubSyncSeed,
        ]

        // Use barrier for thread-safe migration
        Self.migrationQueue.sync(flags: .barrier) {
            for key in possibleKeys {
                if let legacySeed = UserDefaults.standard.string(forKey: key) {
                    // Validate the seed before migration
                    if validateSeed(legacySeed) {
                        // Migrate to Keychain only if not already there
                        if keychain.load(forKey: BackupConfig.KeychainKeys.githubSyncSeed) == nil {
                            keychain.save(legacySeed, forKey: BackupConfig.KeychainKeys.githubSyncSeed)
                            MonoLogger.app.info("Migrated seed from UserDefaults key '\(key)' to Keychain")
                        }
                    }

                    // Remove from UserDefaults after migration
                    UserDefaults.standard.removeObject(forKey: key)
                }
            }

            // Sync UserDefaults changes
            UserDefaults.standard.synchronize()
        }
    }

    /// Cleans up any legacy UserDefaults entries for seed storage
    private func cleanupLegacyUserDefaultsEntry() {
        let possibleKeys = [
            "encryption_seed",
            BackupConfig.KeychainKeys.githubSyncSeed,
        ]

        for key in possibleKeys {
            UserDefaults.standard.removeObject(forKey: key)
        }

        UserDefaults.standard.synchronize()
    }
}

// MARK: - Seed Manager Errors

public enum SeedManagerError: LocalizedError {
    case invalidSeedFormat
    case failedToGetUsername
    case repositoryNotFound
    case failedToReadBackup
    case failedToDecodeBackup
    case failedToParseBackup
    case keychainError(String)
    case seedNotFound

    public var errorDescription: String? {
        switch self {
        case .invalidSeedFormat:
            "Invalid seed phrase format. Must be 20 words."
        case .failedToGetUsername:
            "Could not get GitHub username"
        case .repositoryNotFound:
            "Could not find backup repository"
        case .failedToReadBackup:
            "Could not read backup file"
        case .failedToDecodeBackup:
            "Could not decode backup data"
        case .failedToParseBackup:
            "Could not parse backup data"
        case let .keychainError(message):
            "\(BackupConfig.ErrorDomain.keychain) error: \(message)"
        case .seedNotFound:
            "No seed phrase found in secure storage"
        }
    }
}
