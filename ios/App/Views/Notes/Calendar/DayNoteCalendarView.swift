import TeumApple
import TeumCore
import SwiftUI
#if !EXTENSION
#endif

/// Enhanced calendar view with inline editing capability.
/// Shows notes for selected dates and allows quick editing.
#if !EXTENSION
    struct DayNoteCalendarView: View {
        @State private var selectedDate = Date()
        @State private var showingEditor = false
        @State private var editingText: String = ""
        @State private var isEditing = false
        @EnvironmentObject private var dayNoteManager: DayNoteManager
        @Binding var deepLinkDate: Date?
        @EnvironmentObject var languageManager: LanguageManager

        private var isSunday: Bool {
            Calendar.current.component(.weekday, from: selectedDate) == 1
        }

        private var selectedNote: DayNote? {
            dayNoteManager.notes(for: selectedDate).first
        }

        var body: some View {
            NavigationStack {
                VStack(spacing: 0) {
                    YearScrollView(selectedDate: $selectedDate)
                        .onChange(of: selectedDate) {
                            loadNoteForSelectedDate()
                        }

                    Divider()
                        .padding(.vertical, 16)

                    noteEditingSection

                    Spacer()
                }
                .navigationTitle(NSLocalizedString("navigation_notes_calendar", comment: ""))
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(NSLocalizedString("calendar_today", comment: "")) {
                            selectedDate = Date()
                        }
                        .font(.system(size: 15, weight: .medium))
                    }
                }
                .onAppear {
                    loadNoteForSelectedDate()
                }
                .onChange(of: deepLinkDate) {
                    if let date = deepLinkDate {
                        selectedDate = date
                        deepLinkDate = nil // 처리 후 리셋
                    }
                }
            }
        }

        private var noteEditingSection: some View {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(dateTitle)
                        .font(.headline)
                        .foregroundColor(isSunday ? .red : .primary)

                    Spacer()

                    if !isEditing, selectedNote != nil {
                        Button(NSLocalizedString("action_edit", comment: "")) {
                            startEditing()
                        }
                        .font(.subheadline)
                        .foregroundColor(.blue)
                    }
                }

                if isEditing {
                    VStack(spacing: 12) {
                        TextEditor(text: $editingText)
                            .font(.body)
                            .frame(minHeight: 100)
                            .padding(8)
                            .background(Color(.systemGray6))
                            .cornerRadius(8)

                        HStack {
                            Text("\(editingText.count)/5000")
                                .font(.caption)
                                .foregroundColor(.secondary)

                            Spacer()

                            Button(NSLocalizedString("button_cancel", comment: "")) {
                                cancelEditing()
                            }
                            .foregroundColor(.secondary)

                            Button(NSLocalizedString("button_save", comment: "")) {
                                saveNote()
                            }
                            .foregroundColor(.blue)
                            .disabled(editingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                } else if let note = selectedNote, note.isVisible {
                    Text(note.text)
                        .font(.body)
                        .foregroundColor(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .background(Color(.systemGray6))
                        .cornerRadius(8)
                        .onTapGesture {
                            startEditing()
                        }
                } else {
                    Button(action: startEditing) {
                        HStack {
                            Image(systemName: "plus")
                            Text(NSLocalizedString("calendar_add_note_placeholder", comment: ""))
                        }
                        .foregroundColor(.blue)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .background(Color(.systemGray6))
                        .cornerRadius(8)
                    }
                }
            }
            .padding(.horizontal, 16)
        }

        private var dateTitle: String {
            let formatter = DateFormatter()
            formatter.locale = languageManager.appLocale
            formatter.dateFormat = "EEEE, MMMM d"
            return formatter.string(from: selectedDate)
        }

        private func loadNoteForSelectedDate() {
            editingText = selectedNote?.text ?? ""
            isEditing = false
        }

        private func startEditing() {
            editingText = selectedNote?.text ?? ""
            isEditing = true
        }

        private func cancelEditing() {
            editingText = selectedNote?.text ?? ""
            isEditing = false
        }

        private func saveNote() {
            let trimmedText = editingText.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmedText.isEmpty {
                if let existingNote = selectedNote {
                    // If note has audio/media, keep the note but clear text
                    if existingNote.hasAudioRecording || existingNote.hasMediaAttachments {
                        let note = DayNote(
                            id: existingNote.id,
                            date: existingNote.date,
                            text: "",
                            audioRecordingIds: existingNote.audioRecordingIds,
                            transcriptionStatus: existingNote.transcriptionStatus,
                            mediaAttachmentIds: existingNote.mediaAttachmentIds,
                            mediaAttachments: existingNote.mediaAttachments,
                            deletedAt: existingNote.deletedAt
                        )
                        dayNoteManager.saveNote(note)
                    } else {
                        // Truly empty: delete
                        dayNoteManager.deleteNote(existingNote)
                    }
                }
            } else {
                // Save or update note
                let note = DayNote(
                    id: selectedNote?.id ?? UUID(),
                    date: selectedDate,
                    text: trimmedText
                )
                dayNoteManager.saveNote(note)
            }

            isEditing = false
        }
    }

    #Preview {
        DayNoteCalendarView(deepLinkDate: .constant(nil as Date?))
    }
#endif
