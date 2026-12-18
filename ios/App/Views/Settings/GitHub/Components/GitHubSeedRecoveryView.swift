#if os(iOS) && !EXTENSION
    import SwiftUI
    import TeumApple
    import UIKit

    struct GitHubSeedRecoveryView: View {
        @EnvironmentObject private var syncService: GitHubSyncService
        @Environment(\.dismiss) private var dismiss
        @State private var seedInput = ""
        @State private var isValidating = false
        @State private var showingError = false
        @State private var errorMessage = ""

        var isValidSeed: Bool {
            syncService.validateSeed(seedInput.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        var body: some View {
            NavigationView {
                ScrollView {
                    VStack(spacing: 24) {
                        recoveryHeader
                        seedInputSection
                        pasteButton
                        restoreButton
                        recoveryInfo
                        Spacer(minLength: 20)
                    }
                }
                .navigationBarItems(
                    leading: Button("Cancel") {
                        syncService.showingSeedRecovery = false
                        dismiss()
                    },
                    trailing: Button("Help") {
                        // Show help
                    }
                )
            }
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
        }

        @ViewBuilder
        private var recoveryHeader: some View {
            VStack(spacing: 12) {
                Image(systemName: "key.horizontal.fill")
                    .font(.system(size: 60))
                    .foregroundColor(.accentColor)

                Text("Restore from Recovery Phrase")
                    .font(.title)
                    .fontWeight(.bold)

                Text("Enter your 20-word recovery phrase to restore your encrypted notes.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                    .padding(.horizontal)
            }
            .padding(.top, 20)
        }

        @ViewBuilder
        private var seedInputSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                Text("Recovery Phrase")
                    .font(.caption)
                    .foregroundColor(.secondary)

                TextEditor(text: $seedInput)
                    .font(.system(.body, design: .monospaced))
                    .padding(8)
                    .background(Color.secondary.opacity(0.1))
                    .cornerRadius(8)
                    .frame(minHeight: 100)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(isValidSeed ? Color.green : Color.clear, lineWidth: 2)
                    )

                HStack {
                    if !seedInput.isEmpty {
                        if isValidSeed {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                            Text("Valid recovery phrase")
                                .font(.caption)
                                .foregroundColor(.green)
                        } else {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.red)
                            Text("Invalid recovery phrase")
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }
                    Spacer()

                    Text("\(seedInput.split(separator: " ").count)/20 words")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal)
        }

        @ViewBuilder
        private var pasteButton: some View {
            Button(
                action: {
                    #if !EXTENSION
                        if let clipboard = UIPasteboard.general.string {
                            seedInput = clipboard
                        }
                    #endif
                },
                label: {
                    HStack {
                        Image(systemName: "doc.on.clipboard")
                        Text("Paste from Clipboard")
                    }
                    .font(.footnote)
                    .foregroundColor(.accentColor)
                }
            )
        }

        @ViewBuilder
        private var restoreButton: some View {
            Button(
                action: {
                    restoreFromSeed()
                },
                label: {
                    HStack {
                        if isValidating {
                            ProgressView()
                                .scaleEffect(0.8)
                        } else {
                            Image(systemName: "arrow.down.circle.fill")
                        }
                        Text(isValidating ? "Restoring..." : "Restore Notes")
                    }
                    .primaryActionButton(background: isValidSeed ? Color.accentColor : Color.gray)
                }
            )
            .disabled(!isValidSeed || isValidating)
            .padding(.horizontal)
        }

        @ViewBuilder
        private var recoveryInfo: some View {
            VStack(alignment: .leading, spacing: 12) {
                Label("Your recovery phrase should be 20 words", systemImage: "info.circle")
                    .font(.caption)
                Label("Words should be separated by spaces", systemImage: "space")
                    .font(.caption)
                Label("The phrase is case-sensitive", systemImage: "textformat")
                    .font(.caption)
            }
            .foregroundColor(.secondary)
            .padding()
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(8)
            .padding(.horizontal)
        }

        private func restoreFromSeed() {
            let trimmedSeed = seedInput.trimmingCharacters(in: .whitespacesAndNewlines)
            guard syncService.validateSeed(trimmedSeed) else { return }

            isValidating = true

            Task {
                do {
                    // Set the seed
                    syncService.encryptionSeed = trimmedSeed

                    // Attempt to restore from GitHub
                    try await syncService.restoreFromSeed(trimmedSeed)

                    await MainActor.run {
                        dismiss()
                        syncService.showSuccess("Notes restored successfully!")
                    }
                } catch {
                    await MainActor.run {
                        errorMessage = error.localizedDescription
                        showingError = true
                    }
                }

                await MainActor.run {
                    isValidating = false
                }
            }
        }
    }
#endif
