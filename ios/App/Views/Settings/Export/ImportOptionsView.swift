import TeumCore
import TeumApple
import SwiftUI
import UniformTypeIdentifiers

struct ImportOptionsView: View {
    @EnvironmentObject private var dayNoteManager: DayNoteManager
    @EnvironmentObject var container: AppContainer
    @EnvironmentObject var languageManager: LanguageManager
    @State private var showingFilePicker = false
    @State private var showingImportProgress = false
    @State private var showingError = false
    @State private var errorMessage = ""
    @State private var importResult: TeumCore.ImportResult?
    @State private var importProgress: Double = 0
    @State private var importStatus = "Ready to import"
    @State private var isImporting = false
    @State private var selectedFileURL: URL?

    // Import options
    @State private var selectedFormat: ImportFormat = .zip
    @State private var duplicateStrategy: ImportOptions.DuplicateStrategy = .skip
    @State private var preserveIds = true
    @State private var validateReferences = true
    @State private var importDeleted = true // Default to true to restore deleted notes

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text(NSLocalizedString("notes_import_source", comment: ""))) {
                    Picker(NSLocalizedString("import_format", comment: ""), selection: $selectedFormat) {
                        ForEach(ImportFormat.allCases, id: \.self) { format in
                            Text(format.rawValue).tag(format)
                        }
                    }

                    Button(
                        action: { showingFilePicker = true },
                        label: {
                            Label(NSLocalizedString("import_select_file", comment: ""), systemImage: "doc.badge.plus")
                        }
                    )
                }

                Section(header: Text(NSLocalizedString("import_options", comment: ""))) {
                    Picker(NSLocalizedString("import_duplicate_handling", comment: ""), selection: $duplicateStrategy) {
                        Text(NSLocalizedString("import_skip", comment: "")).tag(ImportOptions.DuplicateStrategy.skip)
                        Text(NSLocalizedString("import_replace", comment: "")).tag(ImportOptions.DuplicateStrategy.replace)
                        Text(NSLocalizedString("import_create_new", comment: "")).tag(ImportOptions.DuplicateStrategy.createNew)
                        Text(NSLocalizedString("import_merge", comment: "")).tag(ImportOptions.DuplicateStrategy.merge)
                    }

                    Toggle(NSLocalizedString("import_preserve_ids", comment: ""), isOn: $preserveIds)
                    Toggle(NSLocalizedString("import_validate_references", comment: ""), isOn: $validateReferences)
                    Toggle(NSLocalizedString("import_deleted_notes", comment: ""), isOn: $importDeleted)
                }

                if let result = importResult {
                    Section(header: Text(NSLocalizedString("import_results", comment: ""))) {
                        ImportResultView(result: result)
                    }
                }

                Section {
                    Text(importStatus)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle(NSLocalizedString("import_notes_title", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(NSLocalizedString("button_cancel", comment: "")) {
                        dismiss()
                    }
                    .disabled(isImporting)
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    if isImporting {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle())
                            .scaleEffect(0.8)
                    } else {
                        Button(NSLocalizedString("button_import", comment: "")) {
                            performImport()
                        }
                        .disabled(selectedFileURL == nil)
                    }
                }
            }
            .sheet(isPresented: $showingFilePicker) {
                DocumentPicker(
                    allowedContentTypes: [UTType(filenameExtension: selectedFormat.fileExtension) ?? .data],
                    onPick: handleFilePicked
                )
            }
            .sheet(isPresented: $showingImportProgress) {
                ImportProgressView(
                    progress: $importProgress,
                    status: $importStatus
                )
            }
            .alert(
                "Import Error",
                isPresented: $showingError,
                actions: {
                    Button("button_ok") {}
                },
                message: {
                    Text(errorMessage)
                }
            )
        }
    }

    private func performImport() {
        guard let url = selectedFileURL else {
            importStatus = "Please select a file to import"
            return
        }

        Task {
            await importFile(from: url)
        }
    }

    private func handleFilePicked(_ url: URL) {
        selectedFileURL = url
        importStatus = "File selected: \(url.lastPathComponent)"
    }

    @MainActor
    private func importFile(from url: URL) async {
        isImporting = true
        showingImportProgress = true
        importProgress = 0
        importStatus = "Reading file..."

        do {
            // Start accessing the security-scoped resource
            guard url.startAccessingSecurityScopedResource() else {
                throw TeumCore.ImportError.fileNotReadable(context: ImportErrorContext(
                    itemType: .zipArchive,
                    itemIdentifier: url.lastPathComponent,
                    itemDescription: nil,
                    failureReason: "Cannot access security-scoped resource"
                ))
            }
            defer { url.stopAccessingSecurityScopedResource() }

            // Check file size for memory management
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            if let fileSize = attributes[.size] as? Int {
                if fileSize > 100_000_000 { // 100MB limit
                    throw TeumCore.ImportError.fileTooLarge(context: ImportErrorContext(
                        itemType: .zipArchive,
                        itemIdentifier: url.lastPathComponent,
                        itemDescription: nil,
                        failureReason: "File exceeds 100MB limit: " +
                            "\(ByteCountFormatter.string(fromByteCount: Int64(fileSize), countStyle: .file))"
                    ))
                }
                importStatus = "Reading " +
                    "\(ByteCountFormatter.string(fromByteCount: Int64(fileSize), countStyle: .file))..."
            }

            // Read file data in background thread to avoid blocking main thread
            let data = try await Task.detached(priority: .userInitiated) {
                try Data(contentsOf: url)
            }.value
            importProgress = 0.2
            importStatus = "Validating data..."

            // Create import options
            let options = ImportOptions(
                duplicateStrategy: duplicateStrategy,
                preserveIds: preserveIds,
                validateReferences: validateReferences,
                importDeleted: importDeleted
            )

            importProgress = 0.3
            importStatus = "Processing notes..."

            // Read the file; notes already stored are decided when they are saved (duplicate strategy).
            let (result, importedNotes) = try await container.noteImporter.importNotes(
                from: data,
                format: selectedFormat,
                options: options
            ) { progress, status in
                await MainActor.run {
                    importProgress = 0.3 + (progress * 0.5) // 30% to 80%
                    importStatus = status
                }
            }

            importProgress = 0.8
            importStatus = "Saving to database..."

            // Save: what the store actually did is the result the user sees.
            guard let saved = await applyImportResult(result, notes: importedNotes) else {
                showingImportProgress = false
                isImporting = false
                return
            }

            importProgress = 1.0
            importStatus = "Import completed: \(saved.imported) added, " +
                "\(saved.updated) replaced or merged, \(saved.skipped) skipped"
            importResult = saved

            // Refresh UI - loadNotes is not async, just call it directly
            let refreshedNotes = dayNoteManager.loadNotes()
            MonoLogger.general.debug("🔍 After import, refreshed notes count: \(refreshedNotes.count)")
            MonoLogger.general.debug("🔍 DayNoteManager.notes count: \(dayNoteManager.notes.count)")

            // Force UI update by triggering objectWillChange
            dayNoteManager.objectWillChange.send()

            // Show success for 2 seconds before dismissing progress
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        } catch {
            errorMessage = error.localizedDescription
            showingError = true
            importStatus = "Import failed: \(error.localizedDescription)"
            importProgress = 0
        }

        showingImportProgress = false
        isImporting = false
    }

    @MainActor
    /// Saves the read notes with the chosen duplicate strategy and returns what was saved: added,
    /// replaced or merged, and skipped (already stored, or in the trash when deleted notes are not
    /// imported). Nil when saving failed; the error is shown.
    private func applyImportResult(_ result: TeumCore.ImportResult, notes: [DayNote]) async -> TeumCore.ImportResult? {
        do {
            _ = try dayNoteManager.createImportBackup()
            let summary = try await dayNoteManager.importNotes(notes, strategy: duplicateStrategy)
            return TeumCore.ImportResult(
                totalProcessed: result.totalProcessed,
                imported: summary.added,
                updated: summary.replaced + summary.merged,
                skipped: result.skipped + summary.skipped,
                failed: result.failed,
                errors: result.errors,
                duration: result.duration
            )
        } catch {
            errorMessage = "Failed to apply import: \(error.localizedDescription)"
            showingError = true
            importStatus = "Import failed during application"
            return nil
        }
    }
}

// MARK: - Import Result View

struct ImportResultView: View {
    let result: TeumCore.ImportResult
    @EnvironmentObject var languageManager: LanguageManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("\(result.imported) imported", systemImage: "checkmark.circle.fill")
                    .foregroundColor(.green)
            }

            if result.updated > 0 {
                HStack {
                    Label("\(result.updated) updated", systemImage: "arrow.triangle.2.circlepath")
                        .foregroundColor(.blue)
                }
            }

            if result.skipped > 0 {
                HStack {
                    Label("\(result.skipped) skipped", systemImage: "minus.circle")
                        .foregroundColor(.orange)
                }
            }

            if result.failed > 0 {
                HStack {
                    Label("\(result.failed) failed", systemImage: "xmark.circle")
                        .foregroundColor(.red)
                }
            }

            Text(String(format: NSLocalizedString("import_time", comment: ""), result.duration))
                .font(.caption)
                .foregroundColor(.secondary)

            if result.failed > 0 {
                ProgressView(value: result.successRate)
                    .progressViewStyle(.linear)
                    .tint(result.successRate > 0.8 ? .green : .orange)
            }
        }
    }
}

// MARK: - Import Progress View

struct ImportProgressView: View {
    @Binding var progress: Double
    @Binding var status: String
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var languageManager: LanguageManager

    var body: some View {
        VStack(spacing: 20) {
            Text(NSLocalizedString("import_progress_title", comment: ""))
                .font(.title2)
                .fontWeight(.semibold)

            ProgressView(value: progress)
                .progressViewStyle(.linear)
                .frame(width: 250)

            Text(status)
                .font(.caption)
                .foregroundColor(.secondary)

            if progress >= 1.0 {
                Button(NSLocalizedString("button_done", comment: "")) {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(40)
        .background(Color(UIColor.systemBackground))
        .cornerRadius(12)
        .shadow(radius: 10)
    }
}

// MARK: - Document Picker

struct DocumentPicker: UIViewControllerRepresentable {
    let allowedContentTypes: [UTType]
    let onPick: (URL) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: allowedContentTypes)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_: UIDocumentPickerViewController, context _: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: DocumentPicker

        init(_ parent: DocumentPicker) {
            self.parent = parent
        }

        func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first {
                parent.onPick(url)
            }
        }
    }
}
