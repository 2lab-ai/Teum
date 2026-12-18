#if os(iOS) && !EXTENSION
    import TeumApple
    import SwiftUI

    // MARK: - Backup Repository List View

    struct BackupRepoListView: View {
        @EnvironmentObject private var syncService: GitHubSyncService
        @ObservedObject var detector: GitHubBackupDetector
        @Environment(\.dismiss) private var dismiss

        let token: String
        let onRepoSelected: (GitHubBackupDetector.BackupRepository) -> Void
        let onCreateNew: () -> Void

        @State private var selectedRepo: GitHubBackupDetector.BackupRepository?
        @State private var showingSeedInput = false
        @State private var showingError = false
        @State private var errorMessage = ""
        @State private var isInitialScan = true

        var body: some View {
            NavigationView {
                ZStack {
                    if detector.isScanning, isInitialScan {
                        ScanningView(detector: detector)
                    } else if detector.detectedRepositories.isEmpty {
                        EmptyStateView {
                            dismiss()
                        }
                    } else {
                        repositoryListView
                    }
                }
                .navigationTitle("Select Backup")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Cancel") {
                            dismiss()
                        }
                    }

                    ToolbarItem(placement: .navigationBarTrailing) {
                        if !detector.isScanning {
                            Button("Refresh") {
                                Task {
                                    await scanRepositories()
                                }
                            }
                        }
                    }
                }
                .task {
                    // Only scan if we don't have any repositories yet
                    // This prevents duplicate scanning when coming from PAT input view
                    if detector.detectedRepositories.isEmpty {
                        await scanRepositories()
                    }
                }
                .alert("Error", isPresented: $showingError) {
                    Button("OK") {}
                } message: {
                    Text(errorMessage)
                }
                .sheet(item: $selectedRepo) { repo in
                    SeedVerificationView(
                        repository: repo,
                        token: token,
                        syncService: syncService
                    ) { validatedRepo in
                        dismiss()
                        onRepoSelected(validatedRepo)
                    }
                }
            }
        }

        // MARK: - Views

        private var repositoryListView: some View {
            ScrollView {
                VStack(spacing: 16) {
                    repositoryListHeader
                    repositoryCards
                    createNewOption
                }
                .padding()
            }
        }

        private var repositoryListHeader: some View {
            VStack(spacing: 8) {
                Label("Found \(detector.detectedRepositories.count) Backup Repository",
                      systemImage: "checkmark.circle.fill")
                    .foregroundColor(.green)
                    .font(.headline)

                Text(NSLocalizedString("github.link.selectBackup", comment: ""))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(Color.green.opacity(0.1))
            .cornerRadius(12)
        }

        private var repositoryCards: some View {
            ForEach(detector.detectedRepositories, id: \.name) { repo in
                BackupRepoCard(repository: repo) {
                    selectedRepo = repo
                }
            }
        }

        private var createNewOption: some View {
            VStack(spacing: 12) {
                Divider()
                    .padding(.vertical)

                Button {
                    dismiss()
                    onCreateNew()
                } label: {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                        Text("Create New Backup Repository")
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.secondary.opacity(0.1))
                    .cornerRadius(12)
                }

                Text("Start fresh with a new backup repository")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }

        // MARK: - Methods

        private func scanRepositories() async {
            isInitialScan = detector.detectedRepositories.isEmpty

            do {
                _ = try await detector.scanForBackupRepositories(token: token)
            } catch {
                errorMessage = error.localizedDescription
                showingError = true
            }
        }
    }

    // MARK: - Scanning View

    private struct ScanningView: View {
        let detector: GitHubBackupDetector

        var body: some View {
            VStack(spacing: 24) {
                ProgressView(value: detector.scanProgress)
                    .progressViewStyle(.circular)
                    .scaleEffect(1.5)

                VStack(spacing: 8) {
                    Text("Scanning Repositories")
                        .font(.headline)

                    Text(detector.scanMessage)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding()
        }
    }

    // MARK: - Empty State View

    private struct EmptyStateView: View {
        let onCreateNew: () -> Void

        var body: some View {
            VStack(spacing: 24) {
                Image(systemName: "folder.badge.questionmark")
                    .font(.system(size: 60))
                    .foregroundColor(.secondary)

                Text("No Backup Repositories Found")
                    .font(.title2)
                    .fontWeight(.semibold)

                Text("No existing Mono backup repositories were found in your GitHub account.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                    .padding(.horizontal)

                Button("Create New Backup") {
                    onCreateNew()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
    }

#endif // os(iOS) && !EXTENSION
