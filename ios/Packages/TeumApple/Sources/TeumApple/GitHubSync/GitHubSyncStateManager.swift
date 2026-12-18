#if os(iOS) && !EXTENSION
    import TeumCore
    import Foundation
    import SwiftUI

    /// Manages the state for GitHub sync operations
    @MainActor
    public final class GitHubSyncStateManager: ObservableObject, GitHubSyncStateManagerProtocol {
        // MARK: - Global Sheets (Unified)

        public enum GitHubSyncSheet: Identifiable, Equatable {
            case unifiedFlow
            case dashboard

            public var id: String {
                switch self {
                case .unifiedFlow: "unifiedFlow"
                case .dashboard: "dashboard"
                }
            }
        }

        // MARK: - Auth State

        // In-progress setup stays in memory until activateConnection() succeeds.
        @Published public var githubToken: String?
        @Published public var githubUsername: String?
        @Published public var repoName: String?
        @Published public var encryptionSeed: String?
        @Published public var generatedSeed: String?
        @Published public var seedCopied = false
        @Published public var userConfirmedSeedSaved = false
        @Published public var showingSeedDisplay = false
        @Published public var showingSeedRecovery = false

        // MARK: - Sync State

        @Published public var isGitHubSyncEnabled = false
        @Published public var isSyncing = false

        @Published public var lastSyncDate: Date? = UserDefaults.standard.object(forKey: BackupConfig.UserDefaultsKeys.githubLastSync) as? Date {
            didSet {
                UserDefaults.standard.set(lastSyncDate, forKey: BackupConfig.UserDefaultsKeys.githubLastSync)
            }
        }

        @Published public var syncedNotesCount: Int = UserDefaults.standard.integer(forKey: BackupConfig.UserDefaultsKeys.githubSyncedNotes) {
            didSet {
                UserDefaults.standard.set(syncedNotesCount, forKey: BackupConfig.UserDefaultsKeys.githubSyncedNotes)
            }
        }

        @Published public var pendingSyncCount = 0

        // MARK: - Full Sync State

        @Published public var isFullSyncEnabled: Bool = UserDefaults.standard.bool(forKey: "fullSyncEnabled") {
            didSet {
                UserDefaults.standard.set(isFullSyncEnabled, forKey: "fullSyncEnabled")
            }
        }

        @Published public var lastFullSyncDate: Date? = UserDefaults.standard.object(forKey: "lastFullSyncDate") as? Date {
            didSet {
                UserDefaults.standard.set(lastFullSyncDate, forKey: "lastFullSyncDate")
            }
        }

        // MARK: - UI State

        @Published public var showingError = false
        @Published public var errorMessage = ""
        @Published public var showingSuccessMessage = false
        @Published public var successMessage = ""
        @Published public var showingDisconnectAlert = false
        @Published public var showingRestoreOptions = false
        @Published public var activeSheet: GitHubSyncSheet?

        // MARK: - Storage State

        @Published public var totalSyncedSize: String = "0 KB"
        @Published public var storagePercentage: Double = 0.0
        @Published public var syncHistory: [DetailedSyncHistoryEntry] = []
        @Published public var storageBreakdown: [StorageBreakdownItem] = []

        // MARK: - Audio Sync State

        @Published public var audioSyncProgress: AudioSyncProgress?
        @Published public var isAudioSyncing = false

        // MARK: - Media Sync State

        @Published public var mediaSyncError: MediaSyncFailure?
        @Published public var hasPartialSyncFailure = false

        // MARK: - Transfer State

        @Published public var isTransferring = false
        @Published public var transferProgress: TransferProgress?
        @Published public var aggregateProgress: AggregateProgress?

        // MARK: - Services

        private let connectionStore: GitHubConnectionStore
        private let subscriptionManager: any ISubscriptionService

        // MARK: - Initialization

        public init(
            keychainService: KeychainServiceProtocol,
            subscriptionManager: any ISubscriptionService
        ) {
            connectionStore = GitHubConnectionStore(keychain: keychainService)
            self.subscriptionManager = subscriptionManager

            // Load credentials after all properties are initialized
            loadStoredCredentials()
        }

        public func loadStoredCredentials() {
            guard let connection = connectionStore.load() else {
                if githubToken == nil, let candidate = connectionStore.recoveryCandidate() {
                    githubUsername = candidate.owner
                    githubToken = candidate.token
                    encryptionSeed = candidate.seed
                }
                return
            }
            githubToken = connection.token
            githubUsername = connection.owner
            encryptionSeed = connection.seed
            repoName = connection.repo
            isGitHubSyncEnabled = true
        }

        func activateConnection() throws {
            guard let githubUsername, let repoName, let githubToken, let encryptionSeed,
                  let connection = GitHubConnection(owner: githubUsername, repo: repoName,
                                                    token: githubToken, seed: encryptionSeed)
            else { throw GitHubConnectionStore.Failure.incompleteConnection }
            try connectionStore.save(connection)
            isGitHubSyncEnabled = true
        }

        func cancelSetup() {
            guard !isGitHubSyncEnabled else { return }
            githubToken = nil
            githubUsername = nil
            repoName = nil
            encryptionSeed = nil
            generatedSeed = nil
            userConfirmedSeedSaved = false
            seedCopied = false
            showingSeedDisplay = false
            showingSeedRecovery = false
        }

        public func clearAllData() {
            connectionStore.disconnect()
            // Clear auth state
            githubToken = nil
            githubUsername = nil

            // Clear seed state
            encryptionSeed = nil
            generatedSeed = nil
            seedCopied = false
            userConfirmedSeedSaved = false
            showingSeedDisplay = false
            showingSeedRecovery = false

            // Clear sync state
            isGitHubSyncEnabled = false
            isSyncing = false
            lastSyncDate = nil
            syncedNotesCount = 0
            repoName = nil
            pendingSyncCount = 0

            // Clear full sync state
            isFullSyncEnabled = false
            lastFullSyncDate = nil

            // Clear UI state
            showingError = false
            errorMessage = ""
            showingSuccessMessage = false
            successMessage = ""
            showingDisconnectAlert = false
            showingRestoreOptions = false
            activeSheet = nil

            // Clear storage state
            totalSyncedSize = "0 KB"
            storagePercentage = 0.0
            syncHistory = []
            storageBreakdown = []

            // Clear audio sync state
            audioSyncProgress = nil
            isAudioSyncing = false

            // Clear transfer state
            isTransferring = false
            transferProgress = nil
            aggregateProgress = nil
        }

        public func showError(_ message: String) {
            errorMessage = message
            showingError = true
        }

        public func showSuccess(_ message: String) {
            successMessage = message
            showingSuccessMessage = true
        }

        // MARK: - Computed Properties

        public var hasGithubSyncFeature: Bool {
            subscriptionManager.hasFeatureSync(.githubSync)
        }

        /// Unified sync/transfer in progress indicator
        public var isAnySyncInProgress: Bool {
            isSyncing || isAudioSyncing || isTransferring
        }

        /// Overall progress percentage combining all transfer types
        public var overallProgressPercentage: Double {
            if let aggregateProgress {
                guard aggregateProgress.totalTasks > 0 else { return 0 }
                return Double(aggregateProgress.completedTasks) / Double(aggregateProgress.totalTasks)
            } else if let audioProgress = audioSyncProgress {
                guard audioProgress.totalFiles > 0 else { return 0 }
                return Double(audioProgress.completedFiles) / Double(audioProgress.totalFiles)
            }
            return 0
        }

        /// Human-readable transfer status
        public var transferStatusText: String {
            if let aggregateProgress {
                let completed = aggregateProgress.completedTasks
                let total = aggregateProgress.totalTasks
                if completed < total {
                    return "Transferring: \(completed)/\(total) files"
                } else {
                    return "Transfer complete"
                }
            } else if isTransferring {
                return "Preparing transfer..."
            } else if isSyncing {
                return "Syncing..."
            }
            return ""
        }

        public var syncStatusInfo: SyncStatusInfo {
            let lastSyncText: String
            if let lastSync = lastSyncDate {
                let formatter = RelativeDateTimeFormatter()
                formatter.unitsStyle = .full
                lastSyncText = formatter.localizedString(for: lastSync, relativeTo: Date())
            } else {
                lastSyncText = NSLocalizedString("Never synced", comment: "")
            }

            return SyncStatusInfo(
                isEnabled: isGitHubSyncEnabled,
                lastSyncText: lastSyncText,
                notesCount: syncedNotesCount,
                repoName: repoName,
                pendingCount: pendingSyncCount
            )
        }

        public var canProceedFromSeedDisplay: Bool {
            seedCopied && userConfirmedSeedSaved
        }

        // MARK: - Validation

        /// Check if all required sync credentials are available
        public var hasAllSyncCredentials: Bool {
            isGitHubSyncEnabled &&
                githubToken != nil &&
                encryptionSeed != nil &&
                repoName != nil &&
                githubUsername != nil
        }

        /// Get a list of missing credentials
        public var missingCredentials: [String] {
            var missing: [String] = []

            if !isGitHubSyncEnabled {
                missing.append("GitHub sync disabled")
            }
            if githubToken == nil {
                missing.append("GitHub token")
            }
            if encryptionSeed == nil {
                missing.append("Encryption seed")
            }
            if repoName == nil {
                missing.append("Repository name")
            }
            if githubUsername == nil {
                missing.append("GitHub username")
            }

            return missing
        }
    }

#endif
