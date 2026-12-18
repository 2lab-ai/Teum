#if os(iOS) && !EXTENSION
    import TeumApple
    import SwiftUI

    enum GitHubSyncAlert: Identifiable {
        case disconnect

        var id: String {
            switch self {
            case .disconnect: "disconnect"
            }
        }
    }

    // MARK: - Active Sheet Management

    // Deprecated: Local ActiveSheet replaced with global activeSheet in state manager

    struct GitHubSyncSettingsView: View {
        @EnvironmentObject private var syncService: GitHubSyncService
        @StateObject private var subscriptionManager = SubscriptionManager.shared
        @State private var activeAlert: GitHubSyncAlert?
        @State private var showingToast = false
        @State private var toastMessage = ""
        // No local sheet subscribers; use unified activeSheet from service

        var body: some View {
            Section {
                if syncService.isGitHubSyncEnabled {
                    enabledStateView
                } else {
                    disabledStateView
                }
            }
            .alert(item: $activeAlert) { alert in
                createAlert(for: alert)
            }
            .onReceive(syncService.$showingError) { showing in
                handleErrorMessage(showing)
            }
            .onReceive(syncService.$showingSuccessMessage) { showing in
                handleSuccessMessage(showing)
            }
            .toast(message: toastMessage, isShowing: $showingToast)
            .sheet(item: Binding(
                get: { syncService.activeSheet },
                set: { syncService.activeSheet = $0 }
            ), onDismiss: {
                // If onboarding sheet was dismissed by swipe, reset unless sync completed
                if !syncService.stateManager.isGitHubSyncEnabled {
                    syncService.cancelOnboardingReset()
                }
            }) { sheetType in
                switch sheetType {
                case .unifiedFlow:
                    GitHubSyncFlowView()
                case .dashboard:
                    GitHubSyncDashboardView()
                }
            }
        }

        @ViewBuilder
        private var enabledStateView: some View {
            VStack(alignment: .leading, spacing: 16) {
                // Header with toggle and help button
                HStack {
                    // Toggle with proper binding to service state
                    Toggle(isOn: Binding(
                        get: { syncService.isGitHubSyncEnabled },
                        set: { newValue in
                            if !newValue {
                                // Only allow turning off, show confirmation alert
                                activeAlert = .disconnect
                            }
                            // Ignore turning on as it's already enabled
                        }
                    )) {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title2)
                                .foregroundColor(.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("GitHub Sync")
                                    .font(.headline)
                                if let repoName = syncService.repoName {
                                    Text(repoName)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    .toggleStyle(SwitchToggleStyle(tint: .green))

                    // Help removed to avoid extra sheets; open Dashboard instead
                    Button(action: { syncService.activeSheet = .dashboard }) {
                        Image(systemName: "questionmark.circle")
                            .font(.title2)
                            .foregroundColor(.accentColor)
                    }
                    .buttonStyle(PlainButtonStyle())
                }

                // Sync status info
                HStack(spacing: 12) {
                    // Last sync
                    Label(syncService.syncStatusInfo.lastSyncText, systemImage: "clock")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Spacer()

                    // Dashboard button
                    Button {
                        syncService.activeSheet = .dashboard
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "gauge.with.dots.needle.bottom.50percent")
                            Text("Dashboard")
                        }
                        .font(.caption)
                        .foregroundColor(.accentColor)
                    }
                }

                // Show pending changes if any
                if syncService.pendingSyncCount > 0 {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                            .font(.caption)
                        Text("\(syncService.pendingSyncCount) changes pending")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }

                // Show media sync error if present
                if let mediaSyncError = syncService.mediaSyncError {
                    MediaSyncErrorView(error: mediaSyncError)
                        .padding(.top, 8)
                }
            }
            .padding(.vertical, 4)
        }

        @ViewBuilder
        private var disabledStateView: some View {
            if subscriptionManager.hasFeature(.githubSync) {
                GitHubSyncVIPDisabledView(syncService: syncService)
            } else {
                GitHubSyncNonVIPView(syncService: syncService)
            }
        }

        private func createAlert(for alert: GitHubSyncAlert) -> Alert {
            switch alert {
            case .disconnect:
                Alert(
                    title: Text("Disconnect GitHub Sync?"),
                    message: Text("""
                    This will stop syncing your notes to GitHub. Your GitHub repository \
                    will remain intact, but no new changes will be synced.
                    """),
                    primaryButton: .destructive(Text("Disconnect")) {
                        syncService.confirmDisconnect()
                    },
                    secondaryButton: .cancel()
                )
            }
        }

        private func handleErrorMessage(_ showing: Bool) {
            if showing, !syncService.errorMessage.isEmpty {
                toastMessage = syncService.errorMessage
                showingToast = true
                syncService.showingError = false
            }
        }

        private func handleSuccessMessage(_ showing: Bool) {
            if showing, !syncService.successMessage.isEmpty {
                toastMessage = syncService.successMessage
                showingToast = true
                syncService.showingSuccessMessage = false
            }
        }

        // All onboarding handled inside unified flow; only Flow and Dashboard remain
    }

    // MARK: - GitHub Repo Link View

    struct GitHubRepoLinkView: View {
        let repoName: String
        @Environment(\.dismiss) private var dismiss
        @EnvironmentObject private var syncService: GitHubSyncService

        var repoURL: String {
            if let username = syncService.githubUsername {
                return "https://github.com/\(username)/\(repoName)"
            }
            return "https://github.com/\(repoName)" // Fallback without username
        }

        var body: some View {
            NavigationView {
                VStack(spacing: 20) {
                    Image(systemName: "link.circle.fill")
                        .font(.system(size: 60))
                        .foregroundColor(.accentColor)

                    Text("Your GitHub Repository")
                        .font(.title2)
                        .fontWeight(.bold)

                    Text(repoName)
                        .font(.system(.title3, design: .monospaced))
                        .padding()
                        .background(Color.secondary.opacity(0.1))
                        .cornerRadius(8)

                    Text("Your notes are encrypted and stored in this private repository.")
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                        .padding(.horizontal)

                    Link(destination: URL(string: repoURL)!) {
                        HStack {
                            Image(systemName: "safari")
                            Text("Open in GitHub")
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .cornerRadius(8)
                        .padding(.horizontal)
                    }

                    Spacer()
                }
                .padding(.top, 40)
                .navigationBarItems(trailing: Button("Done") { dismiss() })
            }
        }
    }

    // MARK: - Preview

    struct GitHubSyncSettingsView_Previews: PreviewProvider {
        static var previews: some View {
            Form {
                GitHubSyncSettingsView()
            }
        }
    }

#endif // os(iOS) && !EXTENSION
