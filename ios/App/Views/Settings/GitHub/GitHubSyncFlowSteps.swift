#if os(iOS) && !EXTENSION
    import TeumApple
    import SwiftUI

    // MARK: - Step Views

    // Plus Subscription Step View for the flow
    struct PlusSubscriptionStepView: View {
        let onComplete: () -> Void
        @ObservedObject private var subscriptionManager = SubscriptionManager.shared
        @State private var showingSubscriptionView = true

        var body: some View {
            ScrollView {
                VStack(spacing: 24) {
                    // Header
                    VStack(spacing: 16) {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 80))
                            .foregroundColor(.purple)
                            .symbolRenderingMode(.hierarchical)

                        Text("Unlock Plus Features")
                            .font(.largeTitle)
                            .fontWeight(.bold)

                        Text("Choose your plan to continue")
                            .font(.title3)
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 20)

                    // Quick feature summary
                    VStack(alignment: .leading, spacing: 12) {
                        FeatureRow(
                            icon: "icloud.and.arrow.up",
                            title: "GitHub Sync",
                            description: "Backup to private repository"
                        )

                        FeatureRow(
                            icon: "phone.fill",
                            title: "Talk Alarm",
                            description: "Wake up with phone calls"
                        )

                        FeatureRow(
                            icon: "brain",
                            title: "Brain Training",
                            description: "Alarm puzzles to start your day"
                        )
                    }
                    .padding()
                    .background(Color.secondary.opacity(0.05))
                    .cornerRadius(16)

                    Button("View Plans") {
                        showingSubscriptionView = true
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .padding()
            }
            .sheet(isPresented: $showingSubscriptionView) {
                PlusSubscriptionView()
            }
            .onChange(of: subscriptionManager.plusStatus) { oldValue, newValue in
                if oldValue.hasAccess == false, newValue.hasAccess == true {
                    onComplete()
                }
            }
            .onAppear {
                // Check if already has access
                if subscriptionManager.plusStatus.hasAccess {
                    onComplete()
                }
            }
        }
    }

    struct PATInputStepView: View {
        let onComplete: () -> Void
        @EnvironmentObject private var syncService: GitHubSyncService

        var body: some View {
            GitHubPATInputView(embeddedInFlow: true) {
                MonoLogger.userInterface.info("➡️ [Flow] Proceeding to new backup (seed generation) from PAT step")
                onComplete()
            }
        }
    }

    struct SeedConfirmationStepView: View {
        let onComplete: () -> Void
        @EnvironmentObject private var syncService: GitHubSyncService

        var body: some View {
            VStack(spacing: 24) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 60))
                    .foregroundColor(.green)

                Text("Seed Phrase Saved")
                    .font(.title)
                    .fontWeight(.bold)

                Text("Make sure you've saved your seed phrase in a secure location. You'll need it to restore your backup.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                    .padding(.horizontal)

                Button(action: onComplete) {
                    Text("Continue")
                        .primaryActionButton(background: Color.accentColor)
                }
                .padding(.horizontal)
            }
            .padding()
        }
    }

    struct RepoCreationStepView: View {
        let isLoading: Bool
        let message: String
        let progress: Double

        var body: some View {
            VStack(spacing: 32) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 60))
                    .foregroundColor(.accentColor)
                    .symbolEffect(.pulse, isActive: isLoading)

                Text("Setting Up Backup")
                    .font(.title)
                    .fontWeight(.bold)

                VStack(spacing: 16) {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)

                    Text(message)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .animation(.easeInOut, value: message)
                }
                .padding(.horizontal, 40)

                if !isLoading {
                    ProgressView()
                        .scaleEffect(1.2)
                }
            }
            .padding()
        }
    }

    // MARK: - Seed Generation (inlined)

    struct SeedGenerationStepView: View {
        let onComplete: () -> Void
        @EnvironmentObject private var syncService: GitHubSyncService
        @State private var isGenerating = true
        @State private var generationFailed = false
        @State private var errorMessage = ""
        @State private var retryCount = 0

        var body: some View {
            if let seed = syncService.generatedSeed, !seed.isEmpty {
                // Continue clears generatedSeed. Advance in the same action before
                // SwiftUI removes the view that displayed the recovery words.
                GitHubSeedDisplayView(onContinue: onComplete)
            } else if isGenerating {
                LoadingSeedGenerationView()
                    .onAppear {
                        // Kick off generation when entering loading state
                        if syncService.generatedSeed == nil {
                            generateSeed()
                        }
                    }
            } else if generationFailed {
                SeedGenerationErrorView(
                    errorMessage: errorMessage,
                    retryCount: retryCount
                ) {
                    generateSeed()
                }
            } else {
                // Always show loading immediately to avoid blank view flashes
                LoadingSeedGenerationView()
                    .onAppear { generateSeed() }
            }
        }

        private func generateSeed() {
            isGenerating = true
            generationFailed = false
            errorMessage = ""

            Task {
                let minDisplay: UInt64 = 600_000_000 // 0.6s minimal display to avoid flicker
                let start = DispatchTime.now().uptimeNanoseconds
                do {
                    // Attempt generation immediately; previously we had a fixed 0.5s delay
                    var success = false
                    await MainActor.run {
                        success = (attemptSeedGeneration() != nil)
                    }
                    let elapsed = DispatchTime.now().uptimeNanoseconds - start
                    if elapsed < minDisplay {
                        try await Task.sleep(nanoseconds: minDisplay - elapsed)
                    }
                    await MainActor.run {
                        if success {
                            isGenerating = false
                        } else {
                            isGenerating = false
                            generationFailed = true
                            retryCount += 1
                            errorMessage = retryCount > 2
                                ? "Unable to generate secure recovery phrase. Please check your device settings and try again."
                                : "Failed to generate recovery phrase. Please try again."
                        }
                    }
                } catch {
                    await MainActor.run {
                        isGenerating = false
                        generationFailed = true
                        retryCount += 1
                        errorMessage = error.localizedDescription
                    }
                }
            }
        }

        private func attemptSeedGeneration() -> String? {
            // SeedManager returns "" when secure seed generation fails.
            syncService.generateNewSeed()
            guard let seed = syncService.generatedSeed, !seed.isEmpty else {
                errorMessage = "⚠️ BIP-39 word list could not be loaded. Cannot generate secure recovery phrase."
                return nil
            }
            return seed
        }
    }

    private struct LoadingSeedGenerationView: View {
        @State private var animationPhase = 0.0

        var body: some View {
            VStack(spacing: 32) {
                ZStack {
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [.accentColor.opacity(0.2), .accentColor.opacity(0.5)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 3
                        )
                        .frame(width: 100, height: 100)
                        .rotationEffect(.degrees(animationPhase))

                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 50))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.accentColor, .accentColor.opacity(0.7)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .symbolEffect(.pulse, isActive: true)
                }

                VStack(spacing: 12) {
                    Text("Generating Recovery Phrase")
                        .font(.title2)
                        .fontWeight(.semibold)

                    Text("Creating a secure 20-word recovery phrase...")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                ProgressView()
                    .progressViewStyle(.circular)
                    .scaleEffect(1.2)
                    .tint(.accentColor)
            }
            .padding()
            .onAppear {
                withAnimation(.linear(duration: 2).repeatForever(autoreverses: false)) {
                    animationPhase = 360
                }
            }
        }
    }

    private struct SeedGenerationErrorView: View {
        let errorMessage: String
        let retryCount: Int
        let onRetry: () -> Void

        @State private var shakeOffset: CGFloat = 0

        var body: some View {
            VStack(spacing: 24) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 60))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.orange, .red],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .offset(x: shakeOffset)
                    .onAppear { shakeAnimation() }

                VStack(spacing: 12) {
                    Text("Generation Failed")
                        .font(.title2)
                        .fontWeight(.bold)

                    Text(errorMessage)
                        .font(.body)
                        .foregroundColor(errorMessage.contains("BIP-39") ? .red : .secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button(action: onRetry) {
                    HStack {
                        Image(systemName: "arrow.clockwise")
                        Text("Retry")
                    }
                    .primaryActionButton(background: Color.accentColor)
                }
                .padding(.horizontal)

                HStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                    Text("Attempt \(retryCount)")
                        .font(.caption)
                    Image(systemName: "arrow.clockwise.circle")
                        .font(.caption)
                }
                .foregroundColor(.secondary)
                .padding()
                .background(Color.secondary.opacity(0.05))
                .cornerRadius(8)
                .padding(.horizontal)
            }
            .padding()
        }

        private func shakeAnimation() {
            withAnimation(.default) { shakeOffset = 0 }
            withAnimation(.easeInOut(duration: 0.1).repeatCount(3, autoreverses: true)) {
                shakeOffset = 5
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                shakeOffset = 0
            }
        }
    }

    struct SetupCompleteStepView: View {
        @EnvironmentObject private var syncService: GitHubSyncService

        var body: some View {
            VStack(spacing: 24) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 80))
                    .foregroundColor(.green)
                    .symbolEffect(.bounce)

                Text("All Set!")
                    .font(.largeTitle)
                    .fontWeight(.bold)

                VStack(spacing: 12) {
                    if let repoName = syncService.repoName {
                        Label(repoName, systemImage: "folder.fill")
                            .font(.system(.body, design: .monospaced))
                            .padding()
                            .background(Color.secondary.opacity(0.1))
                            .cornerRadius(8)
                    }

                    Text("Your notes are now being backed up to GitHub")
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal)

                VStack(spacing: 12) {
                    Label("End-to-end encrypted", systemImage: "lock.shield.fill")
                    Label("Private repository", systemImage: "eye.slash.fill")
                    Label("Automatic sync", systemImage: "arrow.triangle.2.circlepath")
                }
                .font(.subheadline)
                .foregroundColor(.secondary)
                .padding()
                .background(Color.secondary.opacity(0.05))
                .cornerRadius(12)
                .padding(.horizontal)
            }
            .padding()
        }
    }

    // MARK: - Small UI Helper

    struct FeatureRow: View {
        let icon: String
        let title: String
        let description: String

        var body: some View {
            HStack(alignment: .top, spacing: 16) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundColor(.accentColor)
                    .frame(width: 32)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)

                    Text(description)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()
            }
        }
    }

    struct ErrorStepView: View {
        let message: String
        let onRetry: () -> Void

        var body: some View {
            VStack(spacing: 24) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 60))
                    .foregroundColor(.orange)

                Text("Setup Error")
                    .font(.title)
                    .fontWeight(.bold)

                Text(message)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                    .padding(.horizontal)

                Button(action: onRetry) {
                    HStack {
                        Image(systemName: "arrow.clockwise")
                        Text("Try Again")
                    }
                    .primaryActionButton(background: Color.accentColor)
                }
                .padding(.horizontal)
            }
            .padding()
        }
    }

#endif
