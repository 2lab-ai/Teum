import TeumCore
import TeumApple
import SwiftUI

struct TrashView: View {
    @EnvironmentObject private var dayNoteManager: DayNoteManager
    @EnvironmentObject private var languageManager: LanguageManager
    @State private var deletedNotes: [DayNote] = []
    @State private var showingEmptyTrashAlert = false
    @State private var showingRestoreConfirmation = false
    @State private var selectedNoteId: UUID?

    var body: some View {
        Group {
            if deletedNotes.isEmpty {
                emptyStateView
            } else {
                deletedNotesList
            }
        }
        .navigationTitle(NSLocalizedString("notes_deleted_title", comment: ""))
        .navigationBarTitleDisplayMode(.large)
        .alert(
            NSLocalizedString("trash_empty_confirm_title", comment: ""),
            isPresented: $showingEmptyTrashAlert,
            actions: {
                Button(NSLocalizedString("button_cancel", comment: ""), role: .cancel) {}
                Button(NSLocalizedString("trash_empty_confirm_action", comment: ""), role: .destructive) {
                    emptyTrash()
                }
            },
            message: {
                Text(NSLocalizedString("trash_empty_confirm_message", comment: ""))
            }
        )
        .onAppear {
            loadDeletedNotes()
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 20) {
            Image(systemName: "trash")
                .font(.system(size: 60))
                .foregroundColor(Color("textSecondary"))

            Text(NSLocalizedString("trash_no_notes", comment: ""))
                .font(.title2)
                .fontWeight(.semibold)

            Text(NSLocalizedString("trash_retention", comment: ""))
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var deletedNotesList: some View {
        VStack(spacing: 0) {
            List {
                ForEach(groupedDeletedNotes.keys.sorted(by: >), id: \.self) { date in
                    Section(header: Text(sectionHeader(for: date))) {
                        ForEach(groupedDeletedNotes[date] ?? []) { note in
                            DeletedNoteRow(
                                note: note,
                                onRestore: {
                                    restoreNote(note)
                                },
                                onPermanentlyDelete: {
                                    permanentlyDeleteNote(note)
                                }
                            )
                        }
                    }
                }

                // Add spacing at the bottom for the delete button
                Section {
                    Color.clear
                        .frame(height: 60)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
            }
            .listStyle(InsetGroupedListStyle())

            // Prominent Delete All button at the bottom
            VStack(spacing: 8) {
                Divider()

                // Note count indicator
                Text(String(
                    format: NSLocalizedString(deletedNotes.count == 1 ? "trash_count_single" : "trash_count_plural", comment: ""),
                    deletedNotes.count
                ))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.top, 8)

                Button(
                    action: {
                        showingEmptyTrashAlert = true
                    },
                    label: {
                        HStack {
                            Image(systemName: "trash.fill")
                            Text(NSLocalizedString("trash_delete_all", comment: ""))
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.red)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                    }
                )
                .padding(.horizontal)
                .padding(.bottom, 12)
                .background(Color(UIColor.systemBackground))
                .shadow(color: Color.black.opacity(0.1), radius: 5, x: 0, y: -2)
            }
        }
    }

    private var groupedDeletedNotes: [Date: [DayNote]] {
        Dictionary(grouping: deletedNotes) { note in
            Calendar.current.startOfDay(for: note.deletedAt ?? Date())
        }
    }

    private func sectionHeader(for date: Date) -> String {
        let daysAgo = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
        if daysAgo < 7 {
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = languageManager.appLocale
            formatter.dateTimeStyle = .named
            formatter.formattingContext = .beginningOfSentence
            return formatter.localizedString(from: DateComponents(day: -daysAgo))
        } else {
            let formatter = DateFormatter()
            formatter.locale = languageManager.appLocale
            formatter.dateStyle = .medium
            return formatter.string(from: date)
        }
    }

    private func loadDeletedNotes() {
        MonoLogger.general.debug("DEBUG TrashView: loadDeletedNotes called")
        deletedNotes = dayNoteManager.loadDeletedNotes()
            .sorted { ($0.deletedAt ?? Date()) > ($1.deletedAt ?? Date()) }
        MonoLogger.general.debug("DEBUG TrashView: Loaded \(deletedNotes.count) deleted notes")
        for note in deletedNotes.prefix(3) {
            MonoLogger.general.debug(
                "  - Note: \(note.id), deletedAt: \(note.deletedAt?.description ?? "nil"), " +
                    "text: \(String(note.text.prefix(30)))..."
            )
        }
    }

    private func restoreNote(_ note: DayNote) {
        dayNoteManager.restoreNote(id: note.id)
        loadDeletedNotes()
    }

    private func permanentlyDeleteNote(_ note: DayNote) {
        dayNoteManager.permanentlyDeleteNote(id: note.id)
        loadDeletedNotes()
    }

    private func emptyTrash() {
        // Use the new batch empty trash method for better performance
        dayNoteManager.emptyTrash()
        loadDeletedNotes()
    }
}

struct DeletedNoteRow: View {
    let note: DayNote
    let onRestore: () -> Void
    let onPermanentlyDelete: () -> Void

    @EnvironmentObject private var languageManager: LanguageManager
    @State private var showingDeleteConfirmation = false

    var body: some View {
        HStack(spacing: 12) {
            // Note content section
            VStack(alignment: .leading, spacing: 8) {
                // Note preview
                Text(note.text)
                    .lineLimit(2)
                    .font(.body)
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                // Metadata
                VStack(alignment: .leading, spacing: 4) {
                    Label(formattedDate(note.date), systemImage: "calendar")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    if let deletedAt = note.deletedAt {
                        Label(deletedText(deletedAt), systemImage: "trash")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Action buttons
            HStack(spacing: 8) {
                // Restore button
                Button(action: onRestore) {
                    VStack {
                        Image(systemName: "arrow.uturn.backward.circle.fill")
                            .font(.title2)
                            .foregroundColor(.green)
                        Text(NSLocalizedString("trash_restore", comment: ""))
                            .font(.caption2)
                            .foregroundColor(.green)
                    }
                }
                .buttonStyle(PlainButtonStyle())

                // Delete forever button
                Button(
                    action: {
                        showingDeleteConfirmation = true
                    },
                    label: {
                        VStack {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title2)
                                .foregroundColor(.red.opacity(0.8))
                            Text(NSLocalizedString("action_delete", comment: ""))
                                .font(.caption2)
                                .foregroundColor(.red.opacity(0.8))
                        }
                    }
                )
                .buttonStyle(PlainButtonStyle())
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .swipeActions(edge: .leading) {
            Button(action: {
                onRestore()
            }, label: {
                Label(NSLocalizedString("trash_restore", comment: ""), systemImage: "arrow.uturn.backward")
            })
            .tint(.green)
        }
        .swipeActions(edge: .trailing) {
            Button(
                role: .destructive,
                action: {
                    showingDeleteConfirmation = true
                },
                label: {
                    Label(NSLocalizedString("trash_delete_forever", comment: ""), systemImage: "trash.fill")
                }
            )
        }
        .alert(
            NSLocalizedString("trash_delete_forever_confirm_title", comment: ""),
            isPresented: $showingDeleteConfirmation,
            actions: {
                Button(NSLocalizedString("button_cancel", comment: ""), role: .cancel) {}
                Button(NSLocalizedString("action_delete", comment: ""), role: .destructive) {
                    onPermanentlyDelete()
                }
            },
            message: {
                Text(NSLocalizedString("trash_delete_forever_confirm_message", comment: ""))
            }
        )
    }

    private func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = languageManager.appLocale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private func deletedText(_ date: Date) -> String {
        let elapsed = Calendar.current.dateComponents([.day, .hour, .minute], from: Date(), to: date)
        guard elapsed != DateComponents(day: 0, hour: 0, minute: 0) else {
            return NSLocalizedString("trash_deleted_just_now", comment: "")
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = languageManager.appLocale
        return String(format: NSLocalizedString("trash_deleted_ago", comment: ""), formatter.localizedString(from: elapsed))
    }
}

#Preview {
    TrashView()
}
