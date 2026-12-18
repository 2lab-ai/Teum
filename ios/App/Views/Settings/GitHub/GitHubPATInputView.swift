#if os(iOS) && !EXTENSION
    import TeumApple
    import SwiftUI

    struct GitHubPATInputView: View {
        // When embedded in unified flow, avoid nested NavigationView and self-dismiss
        var embeddedInFlow: Bool = false
        var onProceedNewBackup: (() -> Void)?
        @EnvironmentObject private var syncService: GitHubSyncService
        @Environment(\.dismiss) private var dismiss
        @State private var patToken = ""
        @State private var isValidating = false
        @StateObject private var detector = GitHubBackupDetector()
        @State private var showingError = false
        @State private var errorMessage = ""
        @State private var showingHelp = false
        @State private var showingBackupSelection = false
        @State private var showingLink = false
        @State private var skipScanCreateNew = false

        // Content without NavigationView; wrapped conditionally by NavWrapper below
        @ViewBuilder
        private var content: some View {
            ScrollView {
                VStack(spacing: 24) {
                    Button {
                        showingLink = true
                    } label: {
                        Label(NSLocalizedString("github.link.receive", comment: ""), systemImage: "link")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isValidating)
                    .padding(.top)
                    Divider().padding(.horizontal)

                    // Header
                    VStack(spacing: 12) {
                        Image(systemName: "key.icloud.fill")
                            .font(.system(size: 60))
                            .foregroundColor(.accentColor)

                        Text("GitHub Personal Access Token")
                            .font(.title)
                            .fontWeight(.bold)

                        Text("Enter your GitHub Personal Access Token to enable secure backup of your notes.")
                            .multilineTextAlignment(.center)
                            .foregroundColor(.secondary)
                            .padding(.horizontal)
                    }
                    .padding(.top, 20)

                    // PAT Input
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Personal Access Token")
                                .font(.caption)
                                .foregroundColor(.secondary)

                            Spacer()

                            Button(
                                action: {
                                    showingHelp = true
                                },
                                label: {
                                    Image(systemName: "questionmark.circle")
                                        .foregroundColor(.accentColor)
                                }
                            )
                        }

                        SecureField("ghp_xxxxxxxxxxxxxxxxxxxx", text: $patToken)
                            .font(.system(.body, design: .monospaced))
                            .textContentType(.password)
                            .disabled(isValidating)
                            .padding()
                            .background(Color.secondary.opacity(0.1))
                            .cornerRadius(8)

                        Text("Token requires 'repo' scope for private repository access")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal)

                    // Skip scanning option
                    Toggle(isOn: $skipScanCreateNew) {
                        Label("Create new backup without scanning",
                              systemImage: "plus.circle")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal)

                    .disabled(isValidating)

                    // Instructions
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Your token is stored securely in Keychain", systemImage: "lock.fill")
                            .font(.caption)
                        Label("Token is only used to access your private backup repo", systemImage: "shield.fill")
                            .font(.caption)
                        Label("You can revoke access anytime from GitHub", systemImage: "xmark.shield")
                            .font(.caption)
                    }
                    .foregroundColor(.secondary)
                    .padding()
                    .background(Color.secondary.opacity(0.05))
                    .cornerRadius(8)
                    .padding(.horizontal)

                    // Continue button
                    Button(
                        action: {
                            validateAndProceed()
                        },
                        label: {
                            HStack {
                                if isValidating {
                                    ProgressView()
                                        .scaleEffect(0.8)
                                } else {
                                    Image(systemName: "arrow.right.circle.fill")
                                }
                                Text(isValidating ? "Validating..." : "Continue")
                            }
                            .primaryActionButton(background: patToken.isEmpty ? Color.gray : Color.accentColor)
                        }
                    )
                    .disabled(patToken.isEmpty || isValidating)
                    .padding(.horizontal)

                    // Validation & scan progress visualization
                    if isValidating {
                        VStack(spacing: 8) {
                            if detector.isScanning {
                                ProgressView(value: detector.scanProgress)
                                    .progressViewStyle(.linear)
                                    .tint(.accentColor)
                                Text(detector.scanMessage)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            } else {
                                ProgressView()
                                    .progressViewStyle(.circular)
                                    .tint(.accentColor)
                                Text("Validating token...")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.horizontal)
                    }

                    Spacer(minLength: 20)
                }
            }
        }

        var body: some View {
            Group { content }
                .interactiveDismissDisabled(isValidating || syncService.isSyncing)
                .modifier(NavWrapper(embedded: embeddedInFlow) {
                    // Hard reset onboarding per requirement
                    syncService.cancelOnboardingReset()
                    dismiss()
                })
                .alert(
                    "Error",
                    isPresented: $showingError,
                    actions: {
                        Button("OK") {}
                    },
                    message: {
                        Text(errorMessage)
                    }
                )
                .sheet(isPresented: $showingHelp) {
                    GitHubPATHelpView()
                }
                .sheet(isPresented: $showingBackupSelection) {
                    BackupRepoListView(
                        detector: detector,
                        token: patToken,
                        onRepoSelected: { _ in
                            showingBackupSelection = false
                            if !embeddedInFlow { dismiss() }
                        },
                        onCreateNew: {
                            showingBackupSelection = false
                            onProceedNewBackup?()
                        }
                    )
                }
                .sheet(isPresented: $showingLink) {
                    GitHubDeviceLinkView(mode: .receive)
                }
                // Show a blocking overlay when restoration/sync is in progress
                .overlay(alignment: .center) {
                    if syncService.isSyncing {
                        ZStack {
                            Color.black.opacity(0.35).ignoresSafeArea()
                            VStack(spacing: 12) {
                                if syncService.restoreTotalNotes > 0 {
                                    ProgressView(value: Double(syncService.restoreCompletedNotes), total: Double(max(syncService.restoreTotalNotes, 1)))
                                        .tint(.white)
                                    Text("Restoring: \(syncService.restoreCompletedNotes)/\(syncService.restoreTotalNotes) notes")
                                        .font(.subheadline)
                                        .foregroundColor(.white)
                                } else {
                                    ProgressView()
                                        .tint(.white)
                                    Text("Restoring from backup…")
                                        .font(.subheadline)
                                        .foregroundColor(.white)
                                }
                                if !syncService.restoreProgressMessage.isEmpty {
                                    Text(syncService.restoreProgressMessage)
                                        .font(.caption)
                                        .foregroundColor(.white.opacity(0.9))
                                }
                            }
                            .padding(24)
                            .background(Color.black.opacity(0.6))
                            .cornerRadius(12)
                        }
                        .transition(.opacity)
                        .allowsHitTesting(true)
                    }
                }
        }

        private func validateAndProceed() {
            let token = patToken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else { return }
            patToken = token
            isValidating = true
            Task {
                defer { isValidating = false }
                do {
                    let user = try await GitHubAPI(token: token).getCurrentUser(token: token)
                    guard let username = user["login"] as? String else { throw GitHubAPIError.invalidResponse }
                    if !skipScanCreateNew {
                        let repos = try await detector.scanForBackupRepositories(token: token)
                        if !repos.isEmpty {
                            syncService.setToken(token)
                            syncService.setGitHubUsername(username)
                            showingBackupSelection = true
                            return
                        }
                    }
                    syncService.setToken(token)
                    syncService.setGitHubUsername(username)
                    if let proceed = onProceedNewBackup { proceed() } else { syncService.showSeedGeneration() }
                } catch {
                    // A failed scan provides no evidence that the user needs a new repo.
                    errorMessage = NSLocalizedString("github.link.scanFailed", comment: "")
                    showingError = true
                }
            }
        }
    }

    // Wraps content in NavigationView only when not embedded in flow
    private struct NavWrapper: ViewModifier {
        let embedded: Bool
        let onCancel: () -> Void
        func body(content: Content) -> some View {
            if embedded {
                content
            } else {
                NavigationView {
                    content
                        .navigationBarItems(leading: Button("Cancel", action: onCancel))
                }
            }
        }
    }

    // MARK: - Help View section moved to Components/GitHubPATHelpView.swift

    // MARK: - Previews

    struct GitHubPATViews_Previews: PreviewProvider {
        static var previews: some View {
            GitHubPATInputView()
        }
    }

#endif // os(iOS) && !EXTENSION
