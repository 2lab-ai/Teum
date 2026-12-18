#if os(iOS) && !EXTENSION
    import TeumApple
    import SwiftUI

    struct GitHubSyncDashboardView: View {
        @EnvironmentObject private var syncService: GitHubSyncService
        @Environment(\.dismiss) private var dismiss
        @State private var showingLink = false
        @State private var showingDisconnectAlert = false
        @State private var showingSyncToast = false
        @State private var syncToastMessage = ""
        @State private var showingForceAlert = false
        @State private var validationWarnings: [String] = []

        var body: some View {
            NavigationView {
                ScrollView {
                    VStack(spacing: 20) {
                        // Sync Status Card
                        SyncStatusCard()

                        // Manual Sync Button
                        manualSyncButton

                        Button {
                            showingLink = true
                        } label: {
                            Label(NSLocalizedString("github.link.send", comment: ""), systemImage: "iphone.and.arrow.forward")
                        }
                        .buttonStyle(.bordered)
                        .disabled(syncService.isSyncing)

                        // Sync History
                        SyncHistorySection()

                        // Storage Info
                        storageInfoCard

                        // Danger Zone
                        dangerZoneSection
                    }
                    .padding()
                }
                .navigationTitle("GitHub Sync Dashboard")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Done") {
                            dismiss()
                        }
                    }
                }
            }
            .sheet(isPresented: $showingLink) {
                GitHubDeviceLinkView(mode: .send)
            }
            .alert("Disconnect GitHub Sync?", isPresented: $showingDisconnectAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Disconnect", role: .destructive) {
                    syncService.confirmDisconnect()
                    dismiss()
                }
            } message: {
                Text("This will stop syncing your notes to GitHub. Your GitHub repository will remain intact, " +
                    "but no new changes will be synced.")
            }
            .alert("Sync Validation Warning", isPresented: $showingForceAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Force Sync", role: .destructive) {
                    Task {
                        MonoLogger.userInterface.warning("⚠️ User chose to force sync despite warnings")
                        syncToastMessage = "Force syncing..."
                        showingSyncToast = true

                        // Force sync with warning bypass
                        await syncService.triggerManualSync(force: true)

                        await MainActor.run {
                            if !syncService.errorMessage.isEmpty {
                                syncToastMessage = syncService.errorMessage
                            } else {
                                syncToastMessage = "Force sync completed!"
                            }
                            showingSyncToast = true
                        }
                    }
                }
            } message: {
                Text("The following warnings were detected:\n\n" +
                    validationWarnings.map { "• " + $0 }.joined(separator: "\n") +
                    "\n\nDo you want to force sync anyway?")
            }
            .toast(message: syncToastMessage, isShowing: $showingSyncToast)
            .onAppear {
                MonoLogger.userInterface.debug("📱 GitHubSyncDashboardView appeared - setting up sync manager")

                // Force reload credentials and setup coordinator
                syncService.stateManager.loadStoredCredentials()

                syncService.setupSyncManager()

                // Check and log sync readiness
                if syncService.hasSyncCredentials {
                    MonoLogger.userInterface.info("✅ GitHub sync is properly configured")
                } else {
                    let missing = syncService.stateManager.missingCredentials
                    MonoLogger.userInterface.warning("⚠️ GitHub sync not ready. Missing: \(missing.joined(separator: ", "))")
                }
            }
            .onReceive(syncService.$showingSuccessMessage) { showing in
                if showing, !syncService.successMessage.isEmpty {
                    syncToastMessage = syncService.successMessage
                    showingSyncToast = true
                    syncService.showingSuccessMessage = false
                }
            }
            .onReceive(syncService.$showingError) { showing in
                if showing, !syncService.errorMessage.isEmpty {
                    syncToastMessage = syncService.errorMessage
                    showingSyncToast = true
                    syncService.showingError = false
                }
            }
        }

        // MARK: - Components

        @ViewBuilder
        private var manualSyncButton: some View {
            Button {
                MonoLogger.userInterface.info("✅ Sync Now button pressed")
                syncToastMessage = "Starting sync..."
                showingSyncToast = true

                Task {
                    MonoLogger.userInterface.info("✅ Starting manual sync...")

                    // First ensure we have all required data
                    await MainActor.run {
                        // Force reload credentials from storage
                        syncService.stateManager.loadStoredCredentials()

                        // Check if we have everything needed
                        if !syncService.hasSyncCredentials {
                            let missing = syncService.stateManager.missingCredentials
                            syncToastMessage = "Cannot sync. Missing: \(missing.joined(separator: ", "))"
                            showingSyncToast = true
                            MonoLogger.userInterface.error("❌ Sync aborted - missing credentials: \(missing)")
                            return
                        }

                        // Setup coordinator if needed
                        syncService.setupSyncManager()
                    }

                    // Only proceed if we have credentials
                    if syncService.hasSyncCredentials {
                        // Start the sync task
                        await syncService.triggerManualSync()
                        MonoLogger.userInterface.info("✅ Manual sync completed")

                        // Check if error message contains validation warning
                        await MainActor.run {
                            if syncService.errorMessage.contains("validation warnings"),
                               syncService.errorMessage.contains("force sync")
                            {
                                // Extract warnings from error message
                                let lines = syncService.errorMessage.components(separatedBy: "\n")
                                validationWarnings = lines.filter { $0.starts(with: "•") }
                                    .map { String($0.dropFirst(2)) } // Remove bullet point
                                showingForceAlert = true
                                syncService.errorMessage = "" // Clear error to prevent toast
                                syncService.showingError = false
                            }
                        }
                    } else {
                        MonoLogger.userInterface.error("❌ Manual sync skipped - no valid credentials")
                    }

                    // Show completion message
                    await MainActor.run {
                        if !syncService.errorMessage.isEmpty {
                            syncToastMessage = syncService.errorMessage
                        } else {
                            syncToastMessage = "Sync completed successfully!"
                        }
                        showingSyncToast = true

                        // Hide toast after 3 seconds
                        Task {
                            try? await Task.sleep(nanoseconds: 3_000_000_000)
                            showingSyncToast = false
                        }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    if syncService.isSyncing {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    Text(syncService.isSyncing ? "Syncing..." : "Sync Now")
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(syncService.isSyncing ? Color.gray : Color.accentColor)
                .foregroundColor(.white)
                .cornerRadius(10)
            }
            .disabled(syncService.isSyncing || !syncService.hasSyncCredentials)
            .animation(.easeInOut(duration: 0.3), value: syncService.isSyncing)
        }

        @ViewBuilder
        private var storageInfoCard: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text("Storage Usage")
                    .font(.headline)

                VStack(spacing: 8) {
                    // Progress bar
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color(.systemGray5))
                                .frame(height: 8)

                            RoundedRectangle(cornerRadius: 4)
                                .fill(storageColor)
                                .frame(
                                    width: geometry.size.width * min(syncService.storagePercentage / 100, 1.0),
                                    height: 8
                                )
                        }
                    }
                    .frame(height: 8)

                    HStack {
                        Text(syncService.totalSyncedSize)
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Spacer()

                        Text("\(Int(syncService.storagePercentage))% of 1 GB")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .padding()
                .background(Color(.systemGray6))
                .cornerRadius(12)
            }
        }

        private var storageColor: Color {
            if syncService.storagePercentage > 90 {
                .red
            } else if syncService.storagePercentage > 75 {
                .orange
            } else {
                .accentColor
            }
        }

        @ViewBuilder
        private var dangerZoneSection: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text("Danger Zone")
                    .font(.headline)
                    .foregroundColor(.red)

                Button {
                    showingDisconnectAlert = true
                } label: {
                    HStack {
                        Image(systemName: "xmark.circle.fill")
                        Text("Disconnect GitHub Sync")
                        Spacer()
                    }
                    .foregroundColor(.red)
                    .padding()
                    .background(Color(.systemGray6))
                    .cornerRadius(10)
                }
            }
        }
    }

    // MARK: - Preview

    struct GitHubSyncDashboardView_Previews: PreviewProvider {
        static var previews: some View {
            GitHubSyncDashboardView()
        }
    }

#endif // os(iOS) && !EXTENSION
