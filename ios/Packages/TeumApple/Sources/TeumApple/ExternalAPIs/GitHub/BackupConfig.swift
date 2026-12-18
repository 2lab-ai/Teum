import Foundation

/// Central configuration for GitHub backup functionality
public enum BackupConfig {
    // MARK: - Repository Configuration

    public enum Repository {
        public static let primaryRepoName = "mono-widget-backup"
        public static let possibleRepoNames = [primaryRepoName]
        public static let repoDescription = "Encrypted backup for Mono Widget notes"
        public static let isPrivate = true
        public static let autoInit = true
    }

    // MARK: - File Paths

    public enum FilePaths {
        public static let primaryBackupFile = "mono-backup.json"
        public static let audioDirectory = "audio"
        public static let mediaDirectory = "media"
        public static let thumbnailDirectory = "thumbnails"
        // Marker file stored at repository root to quickly detect valid backups
        public static let markerFile = ".2lab-backup.json"
    }

    // MARK: - Size Limits

    public enum SizeLimits {
        public static let maxFileSize: Int64 = 100 * 1024 * 1024 // 100MB
        public static let maxAudioFileSize: Int64 = 50 * 1024 * 1024 // 50MB
        public static let maxImageFileSize: Int64 = 25 * 1024 * 1024 // 25MB
        public static let maxThumbnailSize: Int64 = 1 * 1024 * 1024 // 1MB
        public static let chunkSize: Int = 1024 * 1024 // 1MB chunks for upload
    }

    // MARK: - Keychain Keys

    public enum KeychainKeys {
        public static let githubConnection = "github_connection"
        public static let githubToken = "github_access_token"
        public static let githubSyncSeed = "github_sync_seed"
        public static let githubUsername = "github_username"
    }

    // MARK: - UserDefaults Keys

    public enum UserDefaultsKeys {
        public static let githubSyncEnabled = "github_sync_enabled"
        public static let githubLastSync = "github_last_sync"
        public static let githubSyncedNotes = "github_synced_notes"
        public static let githubRepoName = "github_repo_name"
        public static let githubUsername = "github_username"
    }

    // MARK: - Sync Configuration

    public enum Sync {
        public static let maxRetryAttempts = 3
        public static let retryBackoffMultiplier = 2.0
        public static let initialRetryDelay: TimeInterval = 1.0
        public static let syncTimeout: TimeInterval = 60.0
        public static let backgroundSyncInterval: TimeInterval = 3600.0 // 1 hour
    }

    // MARK: - Commit Messages

    public enum CommitMessages {
        public static func updateBackup() -> String {
            "Update backup - \(Date().ISO8601Format())"
        }

        public static func initialBackup() -> String {
            "Initial backup - \(Date().ISO8601Format())"
        }

        public static func restoreBackup() -> String {
            "Restore backup - \(Date().ISO8601Format())"
        }

        public static func migrateBackup() -> String {
            "Migrate to secure AES-256-GCM encryption - \(Date().ISO8601Format())"
        }

        public static func orphanCommitSync(noteCount: Int, mediaCount: Int) -> String {
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd HH:mm"
            let dateString = dateFormatter.string(from: Date())
            return "Sync: \(dateString) (\(noteCount) notes, \(mediaCount) media)"
        }
    }

    // MARK: - Error Domain

    public enum ErrorDomain {
        public static let gitHubSync = "GitHubSync"
        public static let keychain = "Keychain"
        public static let encryption = "Encryption"
        public static let network = "Network"
    }
}
