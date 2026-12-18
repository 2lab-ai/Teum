#if os(iOS) && !EXTENSION
    import SwiftUI
    import TeumApple
    import TeumCore
    import UniformTypeIdentifiers

    private extension UTType {
        static let teumLink = UTType(exportedAs: "ai.twolab.teum.device-link", conformingTo: .data)
    }

    /// The document never contains the unlock code or unencrypted credentials.
    private struct LinkDocument: FileDocument {
        static let readableContentTypes: [UTType] = [.teumLink]
        let packet: Data

        init(packet: Data) { self.packet = packet }

        init(configuration: ReadConfiguration) throws {
            guard let bytes = configuration.file.regularFileContents,
                  bytes.count <= GitHubConnection.maximumPacketBytes else { throw CocoaError(.fileReadCorruptFile) }
            packet = bytes
        }

        func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
            FileWrapper(regularFileWithContents: packet)
        }
    }

    struct GitHubDeviceLinkView: View {
        enum Mode { case send, receive }
        let mode: Mode
        @EnvironmentObject private var syncService: GitHubSyncService
        @Environment(\.dismiss) private var dismiss
        @Environment(\.scenePhase) private var scenePhase
        @State private var link: GitHubConnection.Link?
        @State private var exporting = false
        @State private var importing = false
        @State private var packet: Data?
        @State private var code = ""
        @State private var approvedRepo: String?
        @State private var connecting = false
        @State private var errorText = ""

        var body: some View {
            NavigationStack {
                Form {
                    Section {
                        Label(NSLocalizedString("github.link.warning", comment: ""), systemImage: "lock.shield")
                        Text(NSLocalizedString("github.link.expiry", comment: ""))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if mode == .send { sendSection } else { receiveSection }
                    if !errorText.isEmpty {
                        Text(errorText).foregroundStyle(.red)
                    }
                }
                .navigationTitle(NSLocalizedString(mode == .send ? "github.link.send" : "github.link.receive", comment: ""))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }.disabled(connecting)
                    }
                }
                .interactiveDismissDisabled(connecting)
            }
            .fileExporter(isPresented: $exporting, document: link.map { LinkDocument(packet: $0.packet) },
                          contentType: .teumLink, defaultFilename: "Teum") { result in
                if case .failure = result { errorText = NSLocalizedString("github.link.fileError", comment: "") }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.teumLink]) { result in
                guard case let .success(url) = result else { return }
                packet = nil
                code = ""
                errorText = ""
                Task {
                    do {
                        packet = try await Task.detached(priority: .userInitiated) {
                            try Self.readPacket(url)
                        }.value
                    } catch {
                        errorText = NSLocalizedString("github.link.fileError", comment: "")
                    }
                }
            }
            .onDisappear {
                link = nil
                packet = nil
                code = ""
            }
        }

        @ViewBuilder private var sendSection: some View {
            Section {
                Text(NSLocalizedString("github.link.sendHelp", comment: ""))
                Button(NSLocalizedString("github.link.create", comment: ""), action: createLink)
            }
            if let link {
                Section {
                    TimelineView(.periodic(from: .now, by: 1)) { tick in
                        if tick.date < link.expires {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(link.code.replacingOccurrences(of: "-", with: " "))
                                    .font(.system(.title3, design: .monospaced).bold())
                                    .privacySensitive()
                                    .redacted(reason: scenePhase == .active ? [] : .privacy)
                                Text(link.expires, style: .timer).monospacedDigit()
                                Button(NSLocalizedString("github.link.save", comment: "")) { exporting = true }
                            }
                        } else {
                            Text(NSLocalizedString("github.link.expired", comment: ""))
                        }
                    }
                }
            }
        }

        @ViewBuilder private var receiveSection: some View {
            Section {
                Text(NSLocalizedString("github.link.receiveHelp", comment: ""))
                Button(NSLocalizedString("github.link.choose", comment: "")) { importing = true }
                if packet != nil {
                    SecureField(NSLocalizedString("github.link.code", comment: ""), text: $code)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                        .onChange(of: code) { _, _ in approvedRepo = nil }
                    Button(NSLocalizedString("github.link.verify", comment: ""), action: preview)
                        .disabled(code.isEmpty)
                }
            }
            .disabled(connecting)
            if let approvedRepo {
                Section {
                    Text(approvedRepo).font(.headline)
                    Text(NSLocalizedString("github.link.confirmHelp", comment: ""))
                    if connecting {
                        ProgressView()
                    } else {
                        Button(NSLocalizedString("github.link.confirm", comment: "")) {
                            connecting = true
                            Task { await connect(to: approvedRepo) }
                        }
                    }
                }
            }
        }

        private func createLink() {
            let state = syncService.stateManager
            errorText = ""
            link = nil
            guard state.isGitHubSyncEnabled, let owner = state.githubUsername, let repo = state.repoName,
                  let token = state.githubToken, let seed = state.encryptionSeed,
                  let connection = GitHubConnection(owner: owner, repo: repo, token: token, seed: seed),
                  let created = try? connection.createLink() else {
                errorText = NSLocalizedString("github.link.failed", comment: "")
                return
            }
            link = created
        }

        nonisolated private static func readPacket(_ url: URL) throws -> Data {
            guard url.isFileURL, url.pathExtension.lowercased() == "teum-link" else { throw CocoaError(.fileReadCorruptFile) }
            let scope = url.startAccessingSecurityScopedResource()
            defer { if scope { url.stopAccessingSecurityScopedResource() } }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            guard let bytes = try handle.read(upToCount: GitHubConnection.maximumPacketBytes + 1),
                  !bytes.isEmpty, bytes.count <= GitHubConnection.maximumPacketBytes else { throw CocoaError(.fileReadCorruptFile) }
            return bytes
        }

        private func preview() {
            errorText = ""
            approvedRepo = nil
            guard let packet, let connection = try? GitHubConnection.openLink(packet: packet, code: code) else {
                errorText = NSLocalizedString("github.link.invalid", comment: "")
                return
            }
            approvedRepo = connection.owner + "/" + connection.repo
        }

        private func connect(to repo: String) async {
            defer { connecting = false }
            errorText = ""
            // Re-authenticate at approval so an open confirmation cannot outlive the link.
            guard let packet, let connection = try? GitHubConnection.openLink(packet: packet, code: code),
                  repo == connection.owner + "/" + connection.repo, !syncService.stateManager.isGitHubSyncEnabled else {
                errorText = NSLocalizedString("github.link.invalid", comment: "")
                approvedRepo = nil
                return
            }
            do {
                try await syncService.connectToBackup(owner: connection.owner, repo: connection.repo,
                                                      token: connection.token, seed: connection.seed)
                dismiss()
            } catch {
                errorText = NSLocalizedString("github.link.failed", comment: "")
            }
        }
    }
#endif
