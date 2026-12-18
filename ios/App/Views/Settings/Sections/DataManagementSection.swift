//
//  DataManagementSection.swift
//  App
//

import TeumApple
import SwiftUI

#if !EXTENSION

    struct DataManagementSection: View {
        @EnvironmentObject var dayNoteManager: DayNoteManager
        @EnvironmentObject var container: AppContainer
        @EnvironmentObject var languageManager: LanguageManager
        @State private var deletedNotesCount: Int = 0
        @State private var selectedFormat: NoteExporter.ExportFormat = .zip
        @State private var includeStatistics = true
        @State private var exportInProgress = false

        var body: some View {
            Section(NSLocalizedString("settings_section_data_management", comment: "")) {
                // Export Notes
                NavigationLink(destination: ExportOptionsView(
                    notes: dayNoteManager.loadAllNotes(includeDeleted: true),
                    selectedFormat: $selectedFormat,
                    includeStatistics: $includeStatistics,
                    exportInProgress: $exportInProgress,
                    exporter: container.noteExporter
                )) {
                    HStack {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundColor(.blue)
                        Text(NSLocalizedString("settings_export_notes", comment: ""))
                        Spacer()
                        Text("\(dayNoteManager.notes.count)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                // Import Notes
                NavigationLink(destination: ImportOptionsView()) {
                    HStack {
                        Image(systemName: "square.and.arrow.down")
                            .foregroundColor(.green)
                        Text(NSLocalizedString("settings_import_notes", comment: ""))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                // Deleted Notes
                NavigationLink(destination: TrashView()) {
                    HStack {
                        Image(systemName: "trash")
                            .foregroundColor(.gray)
                        Text(NSLocalizedString("settings_deleted_notes", comment: ""))
                        Spacer()
                        if deletedNotesCount > 0 {
                            Text("\(deletedNotesCount)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Color(UIColor.systemGray5))
                                .cornerRadius(8)
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .onAppear {
                deletedNotesCount = dayNoteManager.loadDeletedNotes().count
            }
        }
    }

#endif
