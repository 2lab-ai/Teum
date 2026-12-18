#if os(iOS) && !EXTENSION
    import AuthenticationServices
    import Combine
    import TeumCore
    import Foundation
    import SwiftUI
    import UIKit

    /// Main GitHub sync service that coordinates all sync operations
    /// Acts as a facade for UI interaction while delegating to specialized components
    @MainActor
    public class GitHubSyncService: NSObject, ObservableObject {
        // Type aliases for nested types used in views
        public typealias SyncHistoryEntry = DetailedSyncHistoryEntry

        // MARK: - State Management

        public let stateManager: GitHubSyncStateManager

        // MARK: - Published Properties (Read-only facade over State Manager)

        // These properties forward state from the StateManager without creating circular updates
        @Published public var githubToken: String?
        @Published public var showingSeedDisplay = false
        @Published public var showingSeedRecovery = false
        @Published public var generatedSeed: String?
        @Published public var seedCopied = false
        @Published public var userConfirmedSeedSaved = false
        @Published public var encryptionSeed: String?
        @Published public var isGitHubSyncEnabled = false
        @Published public var isSyncing = false
        @Published public var lastSyncDate: Date?
        @Published public var syncedNotesCount = 0
        @Published public var repoName: String?
        @Published public var pendingSyncCount = 0
        @Published public var isFullSyncEnabled = false
        @Published public var lastFullSyncDate: Date?
        @Published public var showingRestoreOptions = false
        @Published public var showingError = false
        @Published public var errorMessage = ""
        @Published public var showingDisconnectAlert = false
        @Published public var showingSuccessMessage = false
        @Published public var successMessage = ""
        @Published public var githubUsername: String?
        @Published public var totalSyncedSize = "0 KB"
        @Published public var storagePercentage = 0.0
        @Published public var syncHistory: [DetailedSyncHistoryEntry] = []
        @Published public var storageBreakdown: [StorageBreakdownItem] = []
        @Published public var audioSyncProgress: AudioSyncProgress?
        @Published public var isAudioSyncing = false
        @Published public var activeSheet: GitHubSyncStateManager.GitHubSyncSheet?

        // MARK: - Services

        let keychainService: KeychainServiceProtocol
        let seedManager: SeedManagerProtocol
        let repositoryManager: GitHubRepositoryManagerProtocol
        let dayNoteManager: any DayNoteProviding
        let audioMetadata: IAudioMetadataService
        var generation = UUID()
        var syncScheduler: QueueBasedSyncScheduler?
        /// The one sync queue; `DayNoteManager` enqueues into the same instance.
        let syncQueueManager: SyncQueueManager
        private var cancellables = Set<AnyCancellable>()

        // Sync services

        let mediaService: IMediaService

        // Media sync tracking
        @Published public var mediaSyncProgress: MediaSyncProgress?
        @Published public var isMediaSyncing = false
        @Published public var mediaSyncError: MediaSyncFailure?
        @Published public var hasPartialSyncFailure = false

        // MARK: - Restore Progress (per-note)

        @Published public var isRestoringNotes = false
        @Published public var restoreTotalNotes: Int = 0
        @Published public var restoreCompletedNotes: Int = 0
        @Published public var restoreProgressMessage: String = ""

        // MARK: - Computed Properties

        public var hasGithubSyncFeature: Bool {
            stateManager.hasGithubSyncFeature
        }

        public var syncStatusInfo: SyncStatusInfo {
            stateManager.syncStatusInfo
        }

        public var canProceedFromSeedDisplay: Bool {
            stateManager.canProceedFromSeedDisplay
        }

        // MARK: - Initialization

        public init(
            stateManager: GitHubSyncStateManager,
            keychainService: KeychainServiceProtocol,
            seedManager: SeedManagerProtocol,
            repositoryManager: GitHubRepositoryManagerProtocol,
            dayNoteManager: any DayNoteProviding,
            syncQueueManager: SyncQueueManager,
            mediaService: IMediaService,
            audioMetadata: IAudioMetadataService
        ) {
            self.stateManager = stateManager
            self.keychainService = keychainService
            self.seedManager = seedManager
            self.repositoryManager = repositoryManager
            self.dayNoteManager = dayNoteManager
            self.syncQueueManager = syncQueueManager
            self.mediaService = mediaService
            self.audioMetadata = audioMetadata

            super.init()

            syncScheduler = QueueBasedSyncScheduler(queue: syncQueueManager) { [weak self] in
                guard let self else { throw CancellationError() }
                try await self.synchronizeConnected(automatic: true)
            }
            setupBindings()
            NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    guard let self else { return }
                    if !self.hasSyncCredentials { self.stateManager.loadStoredCredentials() }
                    self.setupSyncCoordinatorIfNeeded()
                    self.syncScheduler?.trigger()
                }
                .store(in: &cancellables)
            setupSyncCoordinatorIfNeeded()
        }

        private func setupBindings() {
            // Keep pendingSyncCount equal to the queue depth (one queue for the app's lifetime)
            syncQueueManager.$queueCount
                .receive(on: DispatchQueue.main)
                .sink { [weak self] count in
                    self?.stateManager.pendingSyncCount = count
                }
                .store(in: &cancellables)

            // Setup unidirectional bindings from state manager (single source of truth)
            // Service properties are updated from StateManager, but never update back
            // This prevents circular dependencies and infinite loops

            stateManager.$githubToken
                .removeDuplicates()
                .sink { [weak self] value in
                    self?.githubToken = value
                    // Check if we now have all credentials
                    self?.checkAndSetupCoordinatorIfReady()
                }
                .store(in: &cancellables)

            stateManager.$githubUsername
                .removeDuplicates()
                .sink { [weak self] value in
                    self?.githubUsername = value
                    // Check if we now have all credentials
                    self?.checkAndSetupCoordinatorIfReady()
                }
                .store(in: &cancellables)

            stateManager.$encryptionSeed
                .removeDuplicates()
                .sink { [weak self] value in
                    self?.encryptionSeed = value
                    // Check if we now have all credentials
                    self?.checkAndSetupCoordinatorIfReady()
                }
                .store(in: &cancellables)

            stateManager.$generatedSeed
                .removeDuplicates()
                .assign(to: &$generatedSeed)

            stateManager.$seedCopied
                .removeDuplicates()
                .assign(to: &$seedCopied)

            stateManager.$userConfirmedSeedSaved
                .removeDuplicates()
                .assign(to: &$userConfirmedSeedSaved)

            stateManager.$showingSeedDisplay
                .removeDuplicates()
                .assign(to: &$showingSeedDisplay)

            stateManager.$showingSeedRecovery
                .removeDuplicates()
                .assign(to: &$showingSeedRecovery)

            stateManager.$isGitHubSyncEnabled
                .removeDuplicates()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] value in
                    guard let self else { return }
                    // Only update if different to prevent loops
                    if isGitHubSyncEnabled != value {
                        isGitHubSyncEnabled = value
                        // Check if we now have all credentials
                        checkAndSetupCoordinatorIfReady()
                    }
                }
                .store(in: &cancellables)

            stateManager.$isSyncing
                .removeDuplicates()
                .assign(to: &$isSyncing)

            stateManager.$lastSyncDate
                .removeDuplicates()
                .assign(to: &$lastSyncDate)

            stateManager.$syncedNotesCount
                .removeDuplicates()
                .assign(to: &$syncedNotesCount)

            stateManager.$repoName
                .removeDuplicates()
                .sink { [weak self] value in
                    self?.repoName = value
                    // Check if we now have all credentials
                    self?.checkAndSetupCoordinatorIfReady()
                }
                .store(in: &cancellables)

            stateManager.$pendingSyncCount
                .removeDuplicates()
                .assign(to: &$pendingSyncCount)

            stateManager.$isFullSyncEnabled
                .removeDuplicates()
                .assign(to: &$isFullSyncEnabled)

            stateManager.$lastFullSyncDate
                .removeDuplicates()
                .assign(to: &$lastFullSyncDate)

            stateManager.$showingRestoreOptions
                .removeDuplicates()
                .assign(to: &$showingRestoreOptions)

            stateManager.$showingError
                .removeDuplicates()
                .assign(to: &$showingError)

            stateManager.$errorMessage
                .removeDuplicates()
                .assign(to: &$errorMessage)

            stateManager.$showingDisconnectAlert
                .removeDuplicates()
                .assign(to: &$showingDisconnectAlert)

            stateManager.$showingSuccessMessage
                .removeDuplicates()
                .assign(to: &$showingSuccessMessage)

            stateManager.$successMessage
                .removeDuplicates()
                .assign(to: &$successMessage)

            stateManager.$totalSyncedSize
                .removeDuplicates()
                .assign(to: &$totalSyncedSize)

            stateManager.$storagePercentage
                .removeDuplicates()
                .assign(to: &$storagePercentage)

            stateManager.$syncHistory
                .assign(to: &$syncHistory)

            stateManager.$storageBreakdown
                .assign(to: &$storageBreakdown)

            stateManager.$audioSyncProgress
                .assign(to: &$audioSyncProgress)

            stateManager.$isAudioSyncing
                .removeDuplicates()
                .assign(to: &$isAudioSyncing)

            stateManager.$activeSheet
                .removeDuplicates { $0?.id == $1?.id }
                .assign(to: &$activeSheet)

            stateManager.$mediaSyncError
                .assign(to: &$mediaSyncError)

            stateManager.$hasPartialSyncFailure
                .removeDuplicates()
                .assign(to: &$hasPartialSyncFailure)
        }

        private func syncStateFromManager() {
            // Initial sync handled by setupBindings() with unidirectional flow
            // No manual syncing needed - Combine handles it automatically
        }

        // MARK: - Public Methods

        public func startGitHubSync() {
            // Reset transient UI state to avoid stale/blank screens
            resetSeedDisplayState()
            stateManager.generatedSeed = nil

            // Always launch unified flow; VIP/튜토리얼은 플로우 내부 단계에서 처리
            stateManager.activeSheet = nil
            DispatchQueue.main.async { [weak self] in
                self?.stateManager.activeSheet = .unifiedFlow
            }
        }

        // MARK: - Seed Management

        public func generateNewSeed() {
            stateManager.generatedSeed = seedManager.generateNewSeed()
            // In unified onboarding flow, the seed display is rendered inline by the flow.
            // Avoid toggling a global sheet flag which can cause parent view to dismiss/present and flicker.
            if stateManager.activeSheet != .unifiedFlow {
                stateManager.showingSeedDisplay = true
            }
        }

        public func validateSeed(_ seed: String) -> Bool {
            seedManager.validateSeed(seed)
        }

        public func copySeedToClipboard() {
            guard let seed = stateManager.generatedSeed else { return }
            #if !EXTENSION
                UIPasteboard.general.string = seed
            #endif
            stateManager.seedCopied = true // Update state manager directly
        }

        public func proceedWithSeed() {
            guard let seed = stateManager.generatedSeed else {
                MonoLogger.sync.warning("⚠️ proceedWithSeed: No generated seed available")
                return
            }

            stateManager.encryptionSeed = seed
            stateManager.showingSeedDisplay = false
            stateManager.generatedSeed = nil
        }

        public func cancelOnboardingReset() {
            guard !stateManager.isGitHubSyncEnabled else { return }
            generation = UUID()
            stateManager.cancelSetup()
            stateManager.activeSheet = nil
            stateManager.showingSeedDisplay = false
            // Clear transient locals
            generatedSeed = nil
            showingSeedDisplay = false
        }

        /// Reset seed display state when canceling or dismissing
        public func resetSeedDisplayState() {
            stateManager.showingSeedDisplay = false
            stateManager.seedCopied = false
            stateManager.userConfirmedSeedSaved = false
            // Don't clear generatedSeed here as user might want to try again
        }

        public func restoreFromSeed(_ seed: String) async throws {
            guard let token = stateManager.githubToken, let owner = stateManager.githubUsername,
                  let repo = stateManager.repoName else { throw GitHubRevision.Failure.invalidRepository }
            try await connectToBackup(owner: owner, repo: repo, token: token, seed: seed)
        }

        public func createGitHubRepository() async {
            guard let token = stateManager.githubToken, let seed = stateManager.encryptionSeed,
                  !stateManager.isSyncing, !stateManager.isGitHubSyncEnabled else { return }
            let repo = stateManager.repoName ?? "mono-backup-" + UUID().uuidString.prefix(6).lowercased()
            do {
                try await establish(owner: stateManager.githubUsername, repo: repo, token: token, seed: seed, create: true)
                showSuccess("GitHub sync enabled successfully!")
            } catch {
                showError(error.localizedDescription)
            }
        }

        public func triggerManualSync(force _: Bool = false, skipValidation _: Bool = false) async {
            do {
                try await synchronizeConnected()
                showSuccess("Notes synchronized successfully.")
            } catch { showError(error.localizedDescription) }
        }

        /// Get the current scheduler statistics
        public func getSchedulerStats() -> SchedulerStats? {
            syncScheduler?.getStatistics()
        }

        /// Check if automatic sync is running
        public var isAutomaticSyncActive: Bool {
            syncScheduler?.isSchedulerActive ?? false
        }

        public var nextAutomaticSyncText: String {
            guard let date = syncScheduler?.nextScheduledSync else { return "Auto Sync: every 10s while active (idle)" }
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .short
            let rel = formatter.localizedString(for: date, relativeTo: Date())
            return "Auto Sync: every 10s while active (next \(rel))"
        }

        // MARK: - Disconnect

        public func showDisconnectConfirmation() {
            stateManager.showingDisconnectAlert = true
        }

        public func confirmDisconnect() {
            generation = UUID()
            syncScheduler?.stop()
            if let owner = stateManager.githubUsername, let repo = stateManager.repoName {
                let key = GitHubSyncCoordinator.checkpointKey(owner, repo)
                UserDefaults.standard.removeObject(forKey: key)
                UserDefaults.standard.removeObject(forKey: key + ".validator")
            }
            stateManager.clearAllData()
            showSuccess("GitHub sync disconnected")
        }

        func setupSyncCoordinatorIfNeeded() {
            if hasSyncCredentials { syncScheduler?.start() } else { syncScheduler?.stop() }
        }

        public func showSeedGeneration() { generateNewSeed() }

        public func setupSyncManager() {
            stateManager.loadStoredCredentials()
            setupSyncCoordinatorIfNeeded()
        }

        public func refreshSyncCoordinator() { setupSyncManager() }

        public func showError(_ message: String) {
            stateManager.errorMessage = message // Update state manager directly
            stateManager.showingError = true
        }

        public func showSuccess(_ message: String) {
            stateManager.successMessage = message // Update state manager directly
            stateManager.showingSuccessMessage = true
        }

        // MARK: - Helper Methods

        /// Check if all required sync credentials are available
        public var hasSyncCredentials: Bool {
            stateManager.isGitHubSyncEnabled &&
                stateManager.githubToken != nil &&
                stateManager.encryptionSeed != nil &&
                stateManager.repoName != nil &&
                stateManager.githubUsername != nil
        }

        /// Check credentials and setup coordinator if all data is available
        private func checkAndSetupCoordinatorIfReady() {
            if hasSyncCredentials { syncScheduler?.start() }
        }

        // MARK: - Safe Setter Methods

        /// Safely set GitHub token through state manager
        public func setToken(_ token: String?) {
            // StateManager already saves to Keychain in its didSet
            stateManager.githubToken = token
        }

        /// Safely set repository information through state manager
        public func setRepository(username: String?, repoName: String?) {
            stateManager.githubUsername = username
            stateManager.repoName = repoName
        }

        /// Safely set GitHub username through state manager
        public func setGitHubUsername(_ username: String?) {
            stateManager.githubUsername = username
            checkAndSetupCoordinatorIfReady()
        }

        /// Safely set repository name through state manager
        public func setRepoName(_ repoName: String?) {
            stateManager.repoName = repoName
            checkAndSetupCoordinatorIfReady()
        }

        /// Safely enable/disable GitHub sync through state manager
        public func setGitHubSyncEnabled(_ enabled: Bool) {
            stateManager.isGitHubSyncEnabled = enabled
        }

        /// Safely set the encryption seed through state manager
        public func setSeed(_ seed: String?) {
            stateManager.encryptionSeed = seed
        }
    }

#endif // os(iOS) && !EXTENSION
