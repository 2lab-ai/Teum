#if os(iOS) && !EXTENSION
    import TeumApple
    import SwiftUI

    struct SyncStatusCard: View {
        @EnvironmentObject private var syncService: GitHubSyncService

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                // Header
                HStack {
                    Image(systemName: syncService.hasSyncCredentials ?
                        "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundColor(syncService.hasSyncCredentials ? .green : .orange)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(syncService.hasSyncCredentials ? "Sync Active" : "Sync Configuration Incomplete")
                            .font(.headline)
                        if let repoName = syncService.repoName {
                            Text(repoName)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    Spacer()

                    // Sync indicator
                    if syncService.isSyncing {
                        ProgressView()
                            .scaleEffect(0.8)
                    }
                }

                Divider()

                // Status Info
                VStack(alignment: .leading, spacing: 8) {
                    Label(syncService.syncStatusInfo.lastSyncText, systemImage: "clock")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    if syncService.pendingSyncCount > 0 {
                        Label(
                            "\(syncService.pendingSyncCount) changes pending",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.caption)
                        .foregroundColor(.orange)
                    }

                    Label("\(syncService.syncedNotesCount) notes synced", systemImage: "doc.text.fill")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    // Show missing credentials if any
                    if !syncService.hasSyncCredentials {
                        let missing = syncService.stateManager.missingCredentials
                        if !missing.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Missing:")
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.red)
                                ForEach(missing, id: \.self) { item in
                                    Label(item, systemImage: "xmark.circle")
                                        .font(.caption)
                                        .foregroundColor(.red)
                                }
                            }
                            .padding(.top, 8)
                        }
                    }
                }
            }
            .padding()
            .background(Color(.systemGray6))
            .cornerRadius(12)
        }
    }
#endif
