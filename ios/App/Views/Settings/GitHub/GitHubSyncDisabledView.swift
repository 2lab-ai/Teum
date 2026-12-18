#if os(iOS) && !EXTENSION
    import TeumApple
    import SwiftUI

    // MARK: - Disabled State Views

    struct GitHubSyncVIPDisabledView: View {
        @ObservedObject var syncService: GitHubSyncService
        @State private var isProcessingToggle = false

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                // Header with toggle and help button
                HStack {
                    // Toggle row - directly bound to service state with custom action
                    Toggle(isOn: Binding(
                        get: { syncService.isGitHubSyncEnabled },
                        set: { newValue in
                            if newValue, !isProcessingToggle {
                                isProcessingToggle = true
                                syncService.startGitHubSync()
                                // Reset processing flag after a delay to prevent rapid toggling
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                                    isProcessingToggle = false
                                }
                            }
                        }
                    )) {
                        HStack {
                            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                                .font(.title2)
                                .foregroundColor(.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("GitHub Sync")
                                    .font(.headline)
                                Text("Automatically backup notes to GitHub")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .toggleStyle(SwitchToggleStyle(tint: .accentColor))
                    .disabled(isProcessingToggle)

                    // Help button → open unified flow (VIP step inside)
                    Button(action: {
                        syncService.startGitHubSync()
                    }) {
                        Image(systemName: "questionmark.circle")
                            .font(.title2)
                            .foregroundColor(.accentColor)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.vertical, 4)
        }
    }

    struct GitHubSyncNonVIPView: View {
        @ObservedObject var syncService: GitHubSyncService

        var body: some View {
            VStack(spacing: 0) {
                // Header section with description
                HStack {
                    Image(systemName: "crown.fill")
                        .font(.title2)
                        .foregroundColor(.purple)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("GitHub Backup")
                            .font(.headline)
                        Text("VIP Feature")
                            .font(.caption)
                            .foregroundColor(.purple)
                            .fontWeight(.medium)
                    }

                    Spacer()

                    // Help button → open unified flow
                    Button(action: {
                        syncService.startGitHubSync()
                    }) {
                        Image(systemName: "questionmark.circle")
                            .font(.title2)
                            .foregroundColor(.accentColor)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                .padding()
                .background(Color.purple.opacity(0.05))
                .cornerRadius(12)

                // Description
                Text("""
                Automatically backup all your notes to your private \
                GitHub repository with end-to-end encryption
                """)
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.leading)
                .padding(.horizontal)
                .padding(.top, 12)

                // Unlock button opens unified flow (VIP purchase step managed inside)
                Button {
                    syncService.startGitHubSync()
                } label: {
                    HStack {
                        Image(systemName: "star.fill")
                        Text("Subscribe to VIP")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        LinearGradient(
                            gradient: Gradient(colors: [
                                Color.purple,
                                Color.purple.opacity(0.8),
                            ]),
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .foregroundColor(.white)
                    .cornerRadius(8)
                }
                .padding(.horizontal)
                .padding(.top, 16)
            }
            .padding(.vertical, 8)
        }
    }

#endif
