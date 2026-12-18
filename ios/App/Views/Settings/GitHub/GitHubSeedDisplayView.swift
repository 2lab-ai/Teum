#if os(iOS) && !EXTENSION
    import TeumApple
    import SwiftUI
    import UIKit

    struct GitHubSeedDisplayView: View {
        var onContinue: (() -> Void)?
        @EnvironmentObject private var syncService: GitHubSyncService
        @Environment(\.dismiss) private var dismiss
        @State private var currentWordIndex = 0
        @State private var showingAllWords = false
        @State private var isProcessingCopy = false

        var seedWords: [String] {
            syncService.generatedSeed?.split(separator: " ").map(String.init) ?? []
        }

        var body: some View {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 24) {
                    SeedHeaderView()

                    SeedWarningView()

                    // Seed words display
                    if showingAllWords {
                        SeedAllWordsView(seedWords: seedWords)
                    } else {
                        SeedSingleWordView(
                            seedWords: seedWords,
                            currentWordIndex: $currentWordIndex,
                            showingAllWords: $showingAllWords
                        )
                    }

                    // Action buttons
                    actionButtons

                    // Additional info
                    SeedInfoView()

                    Spacer(minLength: 20)
                }
            }
        }

        @ViewBuilder
        private var actionButtons: some View {
            VStack(spacing: 12) {
                copyButton
                confirmationToggle
                continueButton
            }
            .padding(.top, 20)
        }

        @ViewBuilder
        private var copyButton: some View {
            Button(
                action: {
                    copyToClipboard()
                },
                label: {
                    HStack {
                        if isProcessingCopy {
                            ProgressView()
                                .progressViewStyle(.circular)
                                .scaleEffect(0.8)
                                .tint(.white)
                        } else {
                            Image(systemName: syncService.seedCopied
                                ? "checkmark.circle.fill"
                                : "doc.on.doc")
                                .symbolEffect(.bounce,
                                              value: syncService.seedCopied)
                        }
                        Text(syncService.seedCopied ? "Copied!" : "Copy All Words")
                    }
                    .primaryActionButton(
                        background: syncService.seedCopied
                            ? Color.green
                            : (isProcessingCopy ? Color.gray : Color.accentColor)
                    )
                    .animation(.easeInOut(duration: 0.3), value: syncService.seedCopied)
                    .animation(.easeInOut(duration: 0.2), value: isProcessingCopy)
                }
            )
            .disabled(isProcessingCopy)
            .padding(.horizontal)
        }

        @ViewBuilder
        private var confirmationToggle: some View {
            Toggle(isOn: Binding(
                get: { syncService.userConfirmedSeedSaved },
                set: { newValue in
                    // Update both the syncService and stateManager to ensure state consistency
                    syncService.userConfirmedSeedSaved = newValue
                    syncService.stateManager.userConfirmedSeedSaved = newValue
                    MonoLogger.userInterface.info("✅ Seed confirmation toggled: \(newValue)")
                    MonoLogger.userInterface.debug("✅ Can proceed: \(syncService.canProceedFromSeedDisplay)")
                }
            )) {
                Label("I have written down my recovery phrase",
                      systemImage: "checkmark.square")
                    .font(.footnote)
            }
            .padding(.horizontal)
        }

        @ViewBuilder
        private var continueButton: some View {
            Button(
                action: {
                    MonoLogger.userInterface.info("✅ GitHubSeedDisplayView: Continue button pressed")
                    MonoLogger.userInterface.debug("✅ GitHubSeedDisplayView: canProceedFromSeedDisplay = \(syncService.canProceedFromSeedDisplay)")
                    MonoLogger.userInterface.debug("✅ GitHubSeedDisplayView: userConfirmedSeedSaved = \(syncService.userConfirmedSeedSaved)")
                    syncService.proceedWithSeed()
                    if syncService.stateManager.encryptionSeed != nil { onContinue?() }
                },
                label: {
                    HStack {
                        Text("Continue")
                        Image(systemName: "arrow.right.circle.fill")
                            .symbolEffect(.pulse,
                                          isActive: syncService.canProceedFromSeedDisplay)
                    }
                    .primaryActionButton(background: continueButtonBackground)
                    .shadow(
                        color: syncService.canProceedFromSeedDisplay
                            ? .accentColor.opacity(0.3)
                            : .clear,
                        radius: 8,
                        y: 4
                    )
                    .animation(.easeInOut(duration: 0.3),
                               value: syncService.canProceedFromSeedDisplay)
                }
            )
            .disabled(!syncService.canProceedFromSeedDisplay)
            .padding(.horizontal)
        }

        private var continueButtonBackground: some View {
            syncService.canProceedFromSeedDisplay
                ? LinearGradient(
                    colors: [.accentColor, .accentColor.opacity(0.9)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                : LinearGradient(
                    colors: [.gray, .gray.opacity(0.9)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
        }

        private func copyToClipboard() {
            guard !isProcessingCopy else { return }

            isProcessingCopy = true

            // Add a small delay for better UX
            Task {
                try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

                await MainActor.run {
                    syncService.copySeedToClipboard()
                    isProcessingCopy = false

                    // Reset the "Copied!" state after 3 seconds
                    Task {
                        try? await Task.sleep(nanoseconds: 3_000_000_000) // 3 seconds
                        await MainActor.run {
                            syncService.seedCopied = false
                        }
                    }
                }
            }
        }
    }

    // MARK: - Seed Recovery View moved to Components/GitHubSeedRecoveryView.swift

    // MARK: - Previews

    struct GitHubSeedViews_Previews: PreviewProvider {
        static var previews: some View {
            GitHubSeedDisplayView()
        }
    }

#endif // os(iOS) && !EXTENSION
