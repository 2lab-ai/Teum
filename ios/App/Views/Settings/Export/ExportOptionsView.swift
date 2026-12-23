import TeumApple
import TeumCore
import SwiftUI

struct ExportOptionsView: View {
    let notes: [DayNote]
    @Binding var selectedFormat: NoteExporter.ExportFormat
    @Binding var includeStatistics: Bool
    @Binding var exportInProgress: Bool
    let exporter: NoteExporter
    @EnvironmentObject var languageManager: LanguageManager

    @Environment(\.dismiss) private var dismiss
    @State private var showShareSheet = false
    @State private var exportedFileURL: URL?
    @State private var errorMessage: String?
    @State private var showError = false

    var body: some View {
        NavigationView {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(format: NSLocalizedString("export_notes_count", comment: ""), notes.count))
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        let deletedCount = notes.filter { $0.deletedAt != nil }.count
                        if deletedCount > 0 {
                            Text(String(format: NSLocalizedString("export_including_deleted", comment: ""), deletedCount))
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                    }
                } header: {
                    Text(NSLocalizedString("export_summary", comment: ""))
                }

                Section {
                    Picker(NSLocalizedString("import_format", comment: ""), selection: $selectedFormat) {
                        ForEach(NoteExporter.ExportFormat.allCases, id: \.self) { format in
                            HStack {
                                Text(NSLocalizedString(format.rawValue, comment: ""))
                                Spacer()
                                formatIcon(for: format)
                            }
                            .tag(format)
                        }
                    }
                    .pickerStyle(.inline)
                } header: {
                    Text(NSLocalizedString("export_format", comment: ""))
                } footer: {
                    formatDescription
                }

                Section {
                    Toggle(NSLocalizedString("export_include_statistics", comment: ""), isOn: $includeStatistics)
                        .disabled(selectedFormat == .csv)
                } footer: {
                    Text(NSLocalizedString("export_format_description", comment: ""))
                }

                Section {
                    Button {
                        performExport()
                    } label: {
                        HStack {
                            Spacer()
                            if exportInProgress {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle())
                                    .scaleEffect(0.8)
                            } else {
                                Image(systemName: "square.and.arrow.up")
                                Text(NSLocalizedString("export_button", comment: ""))
                            }
                            Spacer()
                        }
                    }
                    .disabled(exportInProgress || notes.isEmpty)
                }
            }
            .navigationTitle(NSLocalizedString("export_options", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(NSLocalizedString("button_cancel", comment: "")) {
                        dismiss()
                    }
                    .disabled(exportInProgress)
                }
            }
            .sheet(
                isPresented: $showShareSheet,
                onDismiss: {
                    // Clean up temporary file
                    if let url = exportedFileURL {
                        try? FileManager.default.removeItem(at: url)
                    }
                },
                content: {
                    if let url = exportedFileURL {
                        ShareSheet(items: [url])
                    }
                }
            )
            .alert(
                NSLocalizedString("export_error", comment: ""),
                isPresented: $showError,
                actions: {
                    Button(NSLocalizedString("button_ok", comment: "")) {
                        errorMessage = nil
                    }
                },
                message: {
                    Text(errorMessage ?? NSLocalizedString("import_unknown_error", comment: ""))
                }
            )
        }
    }

    @ViewBuilder
    private var formatDescription: some View {
        switch selectedFormat {
        case .markdown: Text(NSLocalizedString("export_format_markdown_desc", comment: ""))
        case .csv: Text(NSLocalizedString("export_format_csv_desc", comment: ""))
        case .json: Text(NSLocalizedString("export_format_json_desc", comment: ""))
        case .pdf: Text(NSLocalizedString("export_format_pdf_desc", comment: ""))
        case .zip: Text(NSLocalizedString("export_format_zip_desc", comment: ""))
        }
    }

    private func formatIcon(for format: NoteExporter.ExportFormat) -> some View {
        let iconName = switch format {
        case .markdown:
            "doc.text"
        case .csv:
            "tablecells"
        case .json:
            "curlybraces"
        case .pdf:
            "doc.richtext"
        case .zip:
            "doc.zipper"
        }

        return Image(systemName: iconName)
            .foregroundColor(.secondary)
    }

    private func performExport() {
        exportInProgress = true
        errorMessage = nil

        Task {
            do {
                // Export data
                let data = try exporter.export(
                    notes: notes,
                    format: selectedFormat,
                    includeStatistics: includeStatistics
                )

                // Create temporary file
                let tempDirectory = FileManager.default.temporaryDirectory
                let filename = exporter.generateFilename(format: selectedFormat)
                let fileURL = tempDirectory.appendingPathComponent(filename)

                // Write data to file
                try data.write(to: fileURL)

                // Show share sheet
                await MainActor.run {
                    exportedFileURL = fileURL
                    exportInProgress = false
                    showShareSheet = true
                }
            } catch {
                await MainActor.run {
                    exportInProgress = false
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context _: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        return controller
    }

    func updateUIViewController(_: UIActivityViewController, context _: Context) {
        // No update needed
    }
}

#Preview {
    ExportOptionsView(
        notes: [
            DayNote(text: "Sample note 1"),
            DayNote(text: "Sample note 2"),
        ],
        selectedFormat: .constant(.markdown),
        includeStatistics: .constant(true),
        exportInProgress: .constant(false),
        exporter: {
            // Create a simple mock for preview
            class PreviewAudioMetadataService: IAudioMetadataService {
                var audioRecordingsDirectory: URL? { nil }
                func loadRecordings(ids _: [UUID]) -> [AudioRecording] { [] }
                func loadRecording(id _: UUID) -> AudioRecording? { nil }
                func saveRecording(_: AudioRecording) {}
                func deleteRecording(_: UUID) -> Bool { false }
                func loadAllRecordings() -> [AudioRecording] { [] }
            }
            return NoteExporter(
                logger: ConsoleLogger(),
                zipArchiver: nil,
                audioMetadataService: PreviewAudioMetadataService(),
                mediaManager: nil
            )
        }()
    )
}
