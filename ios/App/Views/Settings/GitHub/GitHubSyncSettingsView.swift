#if os(iOS) && !EXTENSION
import SwiftUI
import TeumApple
import TeumCore
import UIKit

struct GitHubSyncSettingsView: View {
    @EnvironmentObject private var service: GitHubSyncService
    @State private var showing = false

    var body: some View {
        Section {
            Button { showing = true } label: {
                HStack(spacing: 14) {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.title2)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("GitHub").font(.headline)
                        if service.isGitHubSyncEnabled {
                            Text(verbatim: service.repoName ?? "").lineLimit(1)
                                .font(.caption.monospaced()).foregroundStyle(.secondary)
                        } else {
                            Text("Connect or restore a backup").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if service.isSyncing { ProgressView() }
                    else if !service.stateManager.errorMessage.isEmpty {
                        Image(systemName: "exclamationmark.circle")
                    }
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                }.foregroundStyle(.primary).padding(.vertical, 7).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("github.settings")
            .sheet(isPresented: $showing) {
                BackupPanel(state: service.stateManager).environmentObject(service)
            }
            #if TEUM_CAPTURE && targetEnvironment(simulator)
            .onReceive(NotificationCenter.default.publisher(for: CaptureDemo.showGitHub)) { _ in showing = true }
            #endif
        }
    }
}

private struct BackupPanel: View {
    private enum Step { case account, choose, existing, new }
    @ObservedObject var state: GitHubSyncStateManager
    @EnvironmentObject private var service: GitHubSyncService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var step: Step = .account
    @State private var account: GitHubBackupDetector.Account?
    @State private var token = ""
    @State private var repo = ""
    @State private var phrase = ""
    @State private var confirmed = false
    @State private var link = false
    @State private var disconnect = false
    @State private var renewing = false
    @State private var reveal = false
    @State private var message = ""
    @State private var operation: Task<Void, Never>?

    private var busy: Bool { operation != nil || state.isSyncing }
    private var credential: String { token.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                if state.isGitHubSyncEnabled {
                    status
                } else {
                    switch step {
                    case .account:
                        accountForm
                        Section {
                            Button { link = true } label: { Label("Use a device link", systemImage: "link") }
                        }
                    case .choose: chooser
                    case .existing: recovery
                    case .new: creation
                    }
                }
            }
            .disabled(operation != nil)
            .navigationTitle("GitHub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if step != .account && !state.isGitHubSyncEnabled {
                        Button("Back") {
                            message = ""
                            phrase = ""
                            confirmed = false
                            if step == .choose { account = nil; step = .account }
                            else { step = .choose }
                        }.disabled(busy)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.disabled(operation != nil)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if operation != nil {
                    ProgressView("Verifying backup…").padding().frame(maxWidth: .infinity).background(.regularMaterial)
                } else if !message.isEmpty {
                    Label(message, systemImage: "exclamationmark.circle")
                        .font(.footnote).padding().frame(maxWidth: .infinity).background(.regularMaterial)
                }
            }
        }
        .tint(.primary)
        .interactiveDismissDisabled(operation != nil)
        .sheet(isPresented: $link) {
            GitHubDeviceLinkView(mode: state.isGitHubSyncEnabled ? .send : .receive)
                .environmentObject(service)
        }
        .confirmationDialog("Disconnect this device?", isPresented: $disconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) {
                service.confirmDisconnect()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Local notes and the private backup will be kept.") }
        .onAppear {

            #if TEUM_CAPTURE && targetEnvironment(simulator)
            CaptureDemo.openedGitHub = true
            #endif
        }
        .onChange(of: phase) { _, value in if value != .active { reveal = false } }
        .onDisappear { operation?.cancel(); token = ""; phrase = "" }
    }

    private var accountForm: some View {
        Group {
            if !state.isGitHubSyncEnabled {
                Section {
                    Link(destination: URL(string: "https://github.com/signup")!) {
                        Label("Create a GitHub account", systemImage: "person.badge.plus")
                    }
                    .accessibilityIdentifier("github.signup")
                } header: { Text("1 · GitHub account") } footer: {
                    Text("Have an account? Skip this step. Backup is optional.")
                }
            }
            Section {
                Link(destination: URL(string: "https://github.com/settings/personal-access-tokens/new?name=Teum%20Sync&contents=write")!) {
                    Label("Token for an existing backup", systemImage: "arrow.up.right")
                }
                .accessibilityIdentifier("github.issue")
                if !state.isGitHubSyncEnabled {
                    DisclosureGroup("Token for a new backup") {
                        Text("Choose your account and All repositories for creation. This grants Administration and Contents write across your personal repositories. After setup, edit the token on GitHub to allow Contents read and write only on your backup.").font(.subheadline)
                        Link(destination: URL(string: "https://github.com/settings/personal-access-tokens/new?name=Teum%20Backup&description=Create%20a%20private%20Teum%20backup&contents=write&administration=write")!) {
                            Label("Create a token on GitHub", systemImage: "arrow.up.right")
                        }
                        .accessibilityIdentifier("github.issue.create")
                    }
                }
                DisclosureGroup("Which permissions do I need?") {
                    Text("Select your own account. For an existing backup, select its private mono-backup repository and allow Contents read and write.")
                }.font(.subheadline)
            } header: {
                if state.isGitHubSyncEnabled { Text("Replace token") }
                else { Text("2 · Create a token") }
            } footer: {
                Text("Choose an expiration date. Tap Generate token, copy it, then return here.")
            }
            Section {
                SecureField("Personal access token", text: $token)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
                    .accessibilityIdentifier("github.token")
                Button {
                    if state.isGitHubSyncEnabled {
                        perform { try await service.replaceToken(credential); reset() }
                    } else { scan() }
                } label: {
                    if state.isGitHubSyncEnabled { Text("Verify and replace token") }
                    else { Label("Find my backups", systemImage: "magnifyingglass") }
                }.disabled(busy || credential.isEmpty)
            } header: {
                if !state.isGitHubSyncEnabled { Text("3 · Paste your token") }
            } footer: {
                Text("Only GitHub receives this token. Searching does not create a repository.")
            }
        }
    }

    @ViewBuilder private var chooser: some View {
        if let account {
            Section {
                ForEach(account.repositories) { item in
                    Button {
                        repo = item.name
                        phrase = state.githubUsername?.lowercased() == account.login.lowercased() ? state.encryptionSeed ?? "" : ""
                        step = .existing
                        message = ""
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(verbatim: item.name).font(.body.monospaced())
                            HStack {
                                Label(String(item.notesCount), systemImage: "note.text")
                                if let date = item.lastSync { Text(date, style: .date) }
                                Spacer()
                                Image(systemName: "chevron.right")
                            }.font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical, 4)
                    }
                }
                if account.repositories.isEmpty {
                    Text("No accessible backup found. Check access to your private mono-backup-* repositories.")
                }
                if !account.unavailable.isEmpty {
                    DisclosureGroup("Backups that could not be verified") {
                        ForEach(account.unavailable, id: \.self) { name in Text(verbatim: name).font(.caption.monospaced()) }
                    }
                }
                Button("Search again") { scan() }
            } header: { Text(verbatim: "@\(account.login)") }
            Section {
                Button {
                    do {
                        phrase = try BackupCodec.generateSeed()
                        repo = "mono-backup-" + UUID().uuidString.prefix(10).lowercased()
                        step = .new
                        message = ""
                    } catch { message = error.localizedDescription }
                } label: { Label("New private backup", systemImage: "plus") }
            }
        }
    }

    private var recovery: some View {
        Section {
            Text(verbatim: repo).font(.subheadline.monospaced())
            SecureField("20 recovery words", text: $phrase)
                .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
            Button("Verify and merge notes") {
                guard let account else { return }
                let words = phrase.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                guard let seed = BackupCodec.validatedSeed(words) else {
                    message = NSLocalizedString("Check the 20 words and their order.", comment: "")
                    return
                }
                perform {
                    try await service.connectToBackup(owner: account.login, repo: repo, token: credential, seed: seed)
                    reset()
                }
            }.disabled(phrase.isEmpty || busy)
        } footer: {
            Text("Use the original recovery words. This combines the notes on this device with the selected backup.")
        }
    }

    private var creation: some View {
        Section {
            Text(verbatim: repo).font(.subheadline.monospaced())
            secret(phrase)
            Toggle("I saved all 20 words in order", isOn: $confirmed)
            Button("Create and sync") {
                guard let account else { return }
                perform {
                    try await service.createBackup(owner: account.login, repo: repo, token: credential, seed: phrase)
                    reset()
                }
            }.disabled(!confirmed || busy)
        } header: { Text("Recovery words") } footer: {
            Text("Keep these words somewhere safe, separate from the token. Teum cannot recover a lost key.")
        }
    }

    @ViewBuilder private func secret(_ value: String) -> some View {
        if phase == .active {
            Text(verbatim: value).font(.body.monospaced()).lineSpacing(6).privacySensitive()
                .fixedSize(horizontal: false, vertical: true)
            Button("Copy on this device for 60 seconds") {
                UIPasteboard.general.setItems([["public.utf8-plain-text": value]],
                    options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)])
            }
        } else { Image(systemName: "lock.fill") }
    }

    @ViewBuilder private var status: some View {
        Section {
            Text(verbatim: (state.githubUsername ?? "") + "/" + (state.repoName ?? "")).font(.subheadline.monospaced())
            LabeledContent("Synced notes", value: String(state.syncedNotesCount))
            LabeledContent("Pending changes", value: String(state.pendingSyncCount))
            if let date = state.lastSyncDate {
                LabeledContent("Last sync") { Text(date.formatted(date: .abbreviated, time: .standard)) }
            }
            if !state.errorMessage.isEmpty {
                Label(state.errorMessage, systemImage: "exclamationmark.triangle").font(.footnote)
            }
            Button {
                perform { await service.triggerManualSync() }
            } label: { Label("Sync now", systemImage: "arrow.triangle.2.circlepath") }.disabled(busy)
        } header: { Text("Private backup") }
        Section {
            Button { link = true } label: { Label("Link another device", systemImage: "link") }
            DisclosureGroup("Recovery words", isExpanded: $reveal) {
                if reveal, let seed = state.encryptionSeed { secret(seed) }
            }
            Button("Replace token") { renewing.toggle(); token = ""; message = "" }
        }
        if renewing { accountForm }
        Section { Button("Disconnect", role: .destructive) { disconnect = true }.disabled(busy) }
    }

    private func scan() {
        perform {
            let result = try await GitHubBackupDetector().discover(token: credential)
            try Task.checkCancellation()
            account = result
            step = .choose
        }
    }

    private func reset() {
        token = ""
        phrase = ""
        account = nil
        confirmed = false
        renewing = false
        step = .account
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        message = ""
        operation = Task { @MainActor in
            defer { operation = nil }
            do { try await action() }
            catch is CancellationError { return }
            catch BackupCodec.Error.authenticationFailed {
                message = NSLocalizedString("The recovery words do not unlock this backup.", comment: "")
            }
            catch { message = error.localizedDescription }
        }
    }
}
#endif
