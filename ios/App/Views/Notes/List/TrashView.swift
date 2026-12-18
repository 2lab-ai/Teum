import TeumCore
import TeumApple
import SwiftUI

struct TrashView: View {
    @EnvironmentObject private var dayNoteManager: DayNoteManager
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
        .navigationTitle("notes_deleted_title")
        .navigationBarTitleDisplayMode(.large)
        .alert(
            "Empty Trash?",
            isPresented: $showingEmptyTrashAlert,
            actions: {
                Button("Cancel", role: .cancel) {}
                Button("Empty Trash", role: .destructive) {
                    emptyTrash()
                }
            },
            message: {
                Text("All deleted notes will be permanently removed. This action cannot be undone.")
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

            Text("No Deleted Notes")
                .font(.title2)
                .fontWeight(.semibold)

            Text("Deleted notes appear here for 30 days")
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
                Text("\(deletedNotes.count) deleted note\(deletedNotes.count == 1 ? "" : "s")")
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
                            Text("Permanently Delete All")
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
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "Today"
        } else if calendar.isDateInYesterday(date) {
            return "Yesterday"
        } else if let daysAgo = calendar.dateComponents([.day], from: date, to: Date()).day,
                  daysAgo < 7
        {
            return "\(daysAgo) days ago"
        } else {
            let formatter = DateFormatter()
            formatter.locale = Locale.current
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
                        Label("Deleted \(timeAgo(from: deletedAt))", systemImage: "trash")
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
                        Text("Restore")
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
                            Text("Delete")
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
                Label("Restore", systemImage: "arrow.uturn.backward")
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
                    Label("Delete Forever", systemImage: "trash.fill")
                }
            )
        }
        .alert(
            "Delete Forever?",
            isPresented: $showingDeleteConfirmation,
            actions: {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    onPermanentlyDelete()
                }
            },
            message: {
                Text("This note will be permanently deleted and cannot be recovered.")
            }
        )
    }

    private func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private func timeAgo(from date: Date) -> String {
        let components = Calendar.current.dateComponents([.day, .hour, .minute], from: date, to: Date())

        if let days = components.day, days > 0 {
            return "\(days) day\(days == 1 ? "" : "s") ago"
        } else if let hours = components.hour, hours > 0 {
            return "\(hours) hour\(hours == 1 ? "" : "s") ago"
        } else if let minutes = components.minute, minutes > 0 {
            return "\(minutes) minute\(minutes == 1 ? "" : "s") ago"
        } else {
            return "just now"
        }
    }
}

#Preview {
    TrashView()
}
