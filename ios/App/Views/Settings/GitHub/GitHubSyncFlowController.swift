#if os(iOS) && !EXTENSION
    import Combine
    import TeumApple
    import SwiftUI

    // MARK: - Flow Controller

    @MainActor
    class GitHubSyncFlowController: ObservableObject {
        enum FlowStep: Equatable {
            case checkingStatus
            case plusPurchase
            case patInput
            case backupSelection // New step for selecting existing backup
            case seedGeneration
            case seedConfirmation
            case repoCreation
            case restoring // New step for restoration progress
            case complete
            case error(String)
        }

        @Published var currentStep: FlowStep = .checkingStatus
        @Published var isLoading = false
        @Published var loadingMessage = ""
        @Published var progress: Double = 0

        private let syncService: GitHubSyncService
        private let subscriptionManager: SubscriptionManager
        private var cancellables = Set<AnyCancellable>()

        init(syncService: GitHubSyncService, subscriptionManager: SubscriptionManager) {
            self.syncService = syncService
            self.subscriptionManager = subscriptionManager
            setupBindings()
        }

        func startFlow() {
            determineInitialStep()
        }

        private func setupBindings() {
            setupSyncEnabledBinding()
            setupErrorBinding()
        }

        private func setupSyncEnabledBinding() {
            // When sync becomes enabled due to a successful restoration (or external enable),
            // mark the flow as complete if we are in the setup steps.
            syncService.$isGitHubSyncEnabled
                .removeDuplicates()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] enabled in
                    guard let self else { return }
                    if enabled {
                        handleSyncEnabled()
                    }
                }
                .store(in: &cancellables)
        }

        private func setupErrorBinding() {
            // Surface service errors in the flow as an error step
            syncService.$showingError
                .removeDuplicates()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] showing in
                    guard let self else { return }
                    if showing {
                        handleErrorShowing()
                    }
                }
                .store(in: &cancellables)
        }

        private func handleSyncEnabled() {
            if isSetupStep(currentStep) {
                currentStep = .complete
            }
        }

        private func handleErrorShowing() {
            let message = syncService.errorMessage
            if isSetupStep(currentStep) {
                currentStep = .error(message)
                MonoLogger.userInterface.error("🟪 [Flow] showingError → currentStep=.error: \(message)")
            }
        }

        private func isSetupStep(_ step: FlowStep) -> Bool {
            switch step {
            case .checkingStatus, .plusPurchase, .patInput, .backupSelection,
                 .seedGeneration, .seedConfirmation, .repoCreation, .restoring:
                true
            default:
                false
            }
        }

        private func determineInitialStep() {
            // Already syncing? Show complete
            if syncService.stateManager.isGitHubSyncEnabled {
                currentStep = .complete
                return
            }

            // Check GitHub Sync feature
            if !subscriptionManager.hasFeature(.githubSync) {
                currentStep = .plusPurchase
            } else if syncService.stateManager.githubToken != nil, syncService.stateManager.encryptionSeed != nil {
                currentStep = .checkingStatus
                Task { await tryDetectAndRestoreExistingBackup() }
            } else {
                currentStep = .patInput
            }
        }

        func handleVIPPurchaseComplete() {
            // Auto-continue to PAT input
            currentStep = .patInput
        }

        func handlePATComplete() {
            // Only a successful empty scan or an explicit new-backup choice reaches this step.
            syncService.setSeed(nil)
            syncService.setRepoName(nil)
            currentStep = .seedGeneration
        }

        func handleSeedGenerated() {
            MonoLogger.userInterface.info("✅ GitHubSyncFlowController: handleSeedGenerated called")

            // Check if we already have the encryption seed stored
            // (This happens when user clicks Continue in GitHubSeedDisplayView)
            if syncService.stateManager.encryptionSeed != nil {
                MonoLogger.userInterface.info("✅ GitHubSyncFlowController: Seed already stored, moving to repo creation")
                // Skip confirmation step since the seed is already confirmed and stored
                currentStep = .repoCreation
                Task {
                    await createRepository()
                }
            } else {
                MonoLogger.userInterface.info("✅ GitHubSyncFlowController: Moving to seed confirmation")
                // Show confirmation step
                currentStep = .seedConfirmation
            }
        }

        func handleSeedConfirmed() {
            MonoLogger.userInterface.info("✅ GitHubSyncFlowController: handleSeedConfirmed called")
            currentStep = .repoCreation
            Task {
                await createRepository()
            }
        }

        private func createRepository() async {
            isLoading = true
            loadingMessage = "Creating repository and enabling sync..."
            progress = 0.5

            // Use the service's createGitHubRepository method which handles everything
            await syncService.createGitHubRepository()

            // Check if sync was successfully enabled
            if syncService.stateManager.isGitHubSyncEnabled {
                progress = 1.0
                loadingMessage = "Setup complete!"

                // Small delay to show completion
                try? await Task.sleep(nanoseconds: 500_000_000)

                currentStep = .complete

                // Debug: Print to confirm we reached complete state
                MonoLogger.userInterface.info("✅ GitHubSyncFlowController: Setup complete, currentStep = .complete")
            } else if syncService.showingError {
                // Provide specific error context
                let errorMessage = syncService.errorMessage
                if errorMessage.contains("token") {
                    currentStep = .error("GitHub token is invalid or missing. Please check your Personal Access Token.")
                } else if errorMessage.contains("coordinator") {
                    currentStep = .error("Failed to initialize sync system. Please try again or contact support.")
                } else if errorMessage.contains("initial sync") {
                    currentStep = .error("Repository created but initial sync failed. You can retry sync from Settings.")
                } else {
                    // Pass through the actual error from the service
                    currentStep = .error(errorMessage)
                }
            }

            isLoading = false
        }

        // Only pre-existing credentials may enter this path. Never select the newest
        // of several decryptable backups or create a new repo after a network failure.
        private func tryDetectAndRestoreExistingBackup() async {
            let state = syncService.stateManager
            guard let token = state.githubToken, let seed = state.encryptionSeed else {
                currentStep = .patInput
                return
            }

            do {
                if let repo = state.repoName, let owner = state.githubUsername {
                    currentStep = .restoring
                    try await syncService.connectToBackup(owner: owner, repo: repo, token: token, seed: seed)
                    return
                }
                let detector = GitHubBackupDetector()
                let repos = try await detector.scanForBackupRepositories(token: token)
                var matches: [GitHubBackupDetector.BackupRepository] = []
                for repo in repos {
                    guard repo.owner.lowercased() == state.githubUsername?.lowercased() else { continue }
                    if try await detector.validateSeedForRepository(seed: seed, repository: repo, token: token) {
                        matches.append(repo)
                    }
                }
                guard state.githubToken == token, state.encryptionSeed == seed else { return }
                guard matches.count == 1, let selected = matches.first else {
                    currentStep = .patInput
                    return
                }
                currentStep = .restoring
                try await syncService.connectToBackup(owner: selected.owner, repo: selected.name, token: token, seed: seed)
            } catch {
                currentStep = .error(NSLocalizedString("github.link.failed", comment: ""))
            }
        }

        func goBack() {
            switch currentStep {
            case .patInput:
                if !subscriptionManager.hasFeature(.githubSync) {
                    currentStep = .plusPurchase
                }
            case .seedGeneration:
                currentStep = .patInput
            case .seedConfirmation:
                currentStep = .seedGeneration
            case .repoCreation:
                currentStep = .seedConfirmation
            default:
                break
            }
            MonoLogger.userInterface.info("🟪 [Flow] goBack → currentStep=\(currentStep)")
        }

        var canGoBack: Bool {
            switch currentStep {
            case .checkingStatus, .plusPurchase, .complete, .error:
                false
            default:
                true
            }
        }
    }

    // MARK: - Errors

    enum GitHubSyncError: LocalizedError {
        case missingToken
        case missingSeed
        case networkError
        case repoCreationFailed

        var errorDescription: String? {
            switch self {
            case .missingToken:
                "GitHub token is missing"
            case .missingSeed:
                "Encryption seed is missing"
            case .networkError:
                "Network connection failed"
            case .repoCreationFailed:
                "Failed to create repository"
            }
        }
    }

#endif
