#if os(iOS) && !EXTENSION
    import TeumApple
    import TeumCore
    import SwiftUI

    // MARK: - Seed Verification View

    struct SeedVerificationView: View {
        let repository: GitHubBackupDetector.BackupRepository
        let token: String
        let syncService: GitHubSyncService
        let onVerified: (GitHubBackupDetector.BackupRepository) -> Void

        @Environment(\.dismiss) private var dismiss
        @State private var seedPhrase = ""
        @State private var isVerifying = false
        @State private var showingError = false
        @State private var errorMessage = ""
        @State private var showingHelp = false

        var body: some View {
            NavigationView {
                ScrollView {
                    VStack(spacing: 24) {
                        headerView
                        repositoryInfoView
                        seedInputView
                        verifyButton
                        securityNote
                    }
                }
                .interactiveDismissDisabled(isVerifying)
                .navigationTitle("Verify Seed")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Cancel") {
                            dismiss()
                        }.disabled(isVerifying)
                    }
                }
                .alert("Error", isPresented: $showingError) {
                    Button("OK") {}
                } message: {
                    Text(errorMessage)
                }
                .sheet(isPresented: $showingHelp) {
                    SeedHelpView()
                }
            }
        }

        // MARK: - View Components

        private var headerView: some View {
            VStack(spacing: 16) {
                Image(systemName: "key.fill")
                    .font(.system(size: 60))
                    .foregroundColor(.accentColor)

                Text("Enter Seed Phrase")
                    .font(.title2)
                    .fontWeight(.bold)

                Text(NSLocalizedString("github.link.confirmHelp", comment: ""))
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                    .padding(.horizontal)
            }
            .padding(.top)
        }

        private var repositoryInfoView: some View {
            VStack(alignment: .leading, spacing: 8) {
                Label(repository.name, systemImage: "folder.fill")
                    .font(.system(.caption, design: .monospaced))

                HStack {
                    Label("\(repository.notesCount) notes", systemImage: "doc.text")
                    Spacer()
                    Label(repository.displaySize, systemImage: "internaldrive")
                }
                .font(.caption2)
                .foregroundColor(.secondary)
            }
            .padding()
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(8)
            .padding(.horizontal)
        }

        private var seedInputView: some View {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Seed Phrase")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Spacer()

                    Button {
                        showingHelp = true
                    } label: {
                        Image(systemName: "questionmark.circle")
                            .foregroundColor(.accentColor)
                    }
                }

                TextEditor(text: $seedPhrase)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 100)
                    .padding(8)
                    .background(Color.secondary.opacity(0.1))
                    .cornerRadius(8)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)

                Text("Enter your 20-word recovery phrase separated by spaces")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal)
        }

        private var verifyButton: some View {
            Button {
                Task {
                    await verifySeed()
                }
            } label: {
                HStack {
                    if isVerifying {
                        ProgressView()
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: "checkmark.shield")
                    }
                    Text(NSLocalizedString("github.link.confirm", comment: ""))
                }
                .primaryActionButton(background: seedPhrase.isEmpty ? Color.gray : Color.accentColor)
            }
            .disabled(seedPhrase.isEmpty || isVerifying)
            .padding(.horizontal)
        }

        private var securityNote: some View {
            VStack(alignment: .leading, spacing: 8) {
                Label("Your seed phrase is never sent to GitHub", systemImage: "lock.shield")
                Label("Used only to decrypt your backup locally", systemImage: "key.icloud")
            }
            .font(.caption)
            .foregroundColor(.secondary)
            .padding()
            .background(Color.blue.opacity(0.05))
            .cornerRadius(8)
            .padding(.horizontal)
        }

        // MARK: - Methods

        private func verifySeed() async {
            guard let seed = BackupCodec.validatedSeed(seedPhrase) else {
                errorMessage = NSLocalizedString("github.link.seedError", comment: "")
                showingError = true
                return
            }

            isVerifying = true
            defer { isVerifying = false }
            do {
                try await syncService.connectToBackup(owner: repository.owner, repo: repository.name,
                                                      token: token, seed: seed)
                dismiss()
                onVerified(repository)
            } catch {
                errorMessage = NSLocalizedString("github.link.failed", comment: "")
                showingError = true
            }
        }
    }

    // MARK: - Seed Help View

    struct SeedHelpView: View {
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            NavigationView {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("About Seed Phrases")
                            .font(.title2)
                            .fontWeight(.bold)

                        helpInfoSection
                        exampleSection
                    }
                    .padding()
                }
                .navigationTitle("Seed Phrase Help")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Done") {
                            dismiss()
                        }
                    }
                }
            }
        }

        private var helpInfoSection: some View {
            VStack(alignment: .leading, spacing: 12) {
                InfoRow(
                    icon: "key.fill",
                    title: "What is a Seed Phrase?",
                    description: "A 20-word phrase that encrypts and decrypts your backup. It's like a master password for your data."
                )

                InfoRow(
                    icon: "lock.shield.fill",
                    title: "Why is it needed?",
                    description: "Your backup is encrypted end-to-end. Only someone with the seed phrase can decrypt and read your notes."
                )

                InfoRow(
                    icon: "exclamationmark.triangle.fill",
                    title: "Lost Seed Phrase?",
                    description: "If you've lost your seed phrase, you cannot restore from this backup. You'll need to create a new backup."
                )

                InfoRow(
                    icon: "doc.on.clipboard",
                    title: "Where to find it?",
                    description: "Check your password manager, secure notes, or wherever you saved it when creating the backup."
                )
            }
        }

        private var exampleSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                Text("Example Seed Phrase")
                    .font(.caption)
                    .fontWeight(.semibold)

                Text("abandon ability able about above absent absorb abstract absurd abuse access accident")
                    .font(.system(.caption, design: .monospaced))
                    .padding()
                    .background(Color.secondary.opacity(0.1))
                    .cornerRadius(8)
            }
        }
    }

    // MARK: - Info Row

    private struct InfoRow: View {
        let icon: String
        let title: String
        let description: String

        var body: some View {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .foregroundColor(.accentColor)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .fontWeight(.medium)
                    Text(description)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

#endif // os(iOS) && !EXTENSION
