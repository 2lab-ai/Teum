#if os(iOS) && !EXTENSION
    import TeumApple
    import SwiftUI

    // MARK: - Flow View

    struct GitHubSyncFlowView: View {
        @EnvironmentObject private var syncService: GitHubSyncService

        var body: some View {
            GitHubSyncFlowInnerView(syncService: syncService)
        }
    }

    private struct GitHubSyncFlowInnerView: View {
        @Environment(\.dismiss) private var dismiss
        @EnvironmentObject private var syncService: GitHubSyncService
        @StateObject private var flowController: GitHubSyncFlowController

        init(syncService: GitHubSyncService) {
            _flowController = StateObject(wrappedValue: GitHubSyncFlowController(
                syncService: syncService,
                subscriptionManager: SubscriptionManager.shared
            ))
        }

        var body: some View {
            NavigationView {
                ZStack {
                    Color(.systemGroupedBackground)
                        .ignoresSafeArea()

                    flowContent
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing),
                            removal: .move(edge: .leading)
                        ))
                }
                .navigationTitle(navigationTitle)
                .navigationBarTitleDisplayMode(.inline)
                // No Back/Cancel buttons; use swipe-down to dismiss
            }
            .interactiveDismissDisabled(syncService.isSyncing || flowController.isLoading)
            .onAppear {
                flowController.startFlow()
            }
            // onDisappear handled at sheet level (Settings). No local cancel needed.
        }

        @ViewBuilder
        private var flowContent: some View {
            switch flowController.currentStep {
            case .checkingStatus:
                ProgressView("Checking status...")
                    .padding()

            case .plusPurchase:
                PlusSubscriptionStepView {
                    withAnimation {
                        flowController.handleVIPPurchaseComplete()
                    }
                }

            case .patInput:
                PATInputStepView {
                    withAnimation {
                        flowController.handlePATComplete()
                    }
                }

            case .seedGeneration:
                SeedGenerationStepView {
                    withAnimation {
                        flowController.handleSeedGenerated()
                    }
                }

            case .seedConfirmation:
                SeedConfirmationStepView {
                    withAnimation {
                        flowController.handleSeedConfirmed()
                    }
                }

            case .backupSelection:
                // This case is handled separately in PAT input view
                ProgressView("Checking for existing backups...")
                    .padding()

            case .repoCreation:
                RepoCreationStepView(
                    isLoading: flowController.isLoading,
                    message: flowController.loadingMessage,
                    progress: flowController.progress
                )

            case .restoring:
                VStack(spacing: 16) {
                    Image(systemName: "arrow.down.doc.fill")
                        .font(.system(size: 48))
                        .foregroundColor(.accentColor)
                    Text("Restoring from Backup")
                        .font(.title3)
                        .fontWeight(.semibold)

                    if syncService.restoreTotalNotes > 0 {
                        VStack(spacing: 8) {
                            ProgressView(value: Double(syncService.restoreCompletedNotes), total: Double(max(syncService.restoreTotalNotes, 1)))
                                .progressViewStyle(.linear)
                            Text("\(syncService.restoreCompletedNotes)/\(syncService.restoreTotalNotes) notes")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.horizontal)
                    } else {
                        ProgressView()
                            .progressViewStyle(.circular)
                    }

                    if !syncService.restoreProgressMessage.isEmpty {
                        Text(syncService.restoreProgressMessage)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
                .padding()

            case .complete:
                SetupCompleteStepView()
                    .onAppear {
                        MonoLogger.userInterface.info("✅ GitHubSyncFlowView: Complete view appeared, auto-dismissing in 2 seconds")
                        // Auto-dismiss after 2 seconds with explicit main thread execution
                        Task {
                            try? await Task.sleep(nanoseconds: 2_000_000_000)
                            await MainActor.run {
                                MonoLogger.userInterface.info("✅ GitHubSyncFlowView: Dismissing now")
                                dismiss()
                            }
                        }
                    }

            case let .error(message):
                ErrorStepView(message: message) {
                    flowController.startFlow()
                }
            }
        }

        private var navigationTitle: String {
            switch flowController.currentStep {
            case .plusPurchase:
                "Get Plus Access"
            case .patInput:
                "GitHub Token"
            case .seedGeneration, .seedConfirmation:
                "Encryption Setup"
            case .repoCreation:
                "Creating Backup"
            case .complete:
                "Setup Complete"
            default:
                "GitHub Backup"
            }
        }
    }

    struct GitHubSyncFlowView_Previews: PreviewProvider {
        static var previews: some View {
            Group {
                GitHubSyncFlowView()
            }
        }
    }

#endif
