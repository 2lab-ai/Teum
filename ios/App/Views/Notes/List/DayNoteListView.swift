import AVFoundation
import TeumCore
import TeumApple
#if !EXTENSION
#endif
import SwiftUI

/// Lists existing notes and lets the user add or edit a note.
#if !EXTENSION
    struct DayNoteListView: View {
        var showQuickNote: Bool = true
        @EnvironmentObject var dayNoteManager: DayNoteManager
        @EnvironmentObject var themeManager: ThemeManager
        @EnvironmentObject var languageManager: LanguageManager
        @Binding var deepLinkDate: Date?
        @Binding var deepLinkNoteID: UUID?
        /// Told whenever one of this list's sheets (note editor, search) opens or closes.
        var onSheetPresentedChange: (Bool) -> Void = { _ in }
        @State private var selectedNote: DayNote?
        @State private var showingEditor = false
        @State private var isCreatingNew = false
        @State private var quickNoteText = ""
        @FocusState private var isQuickNoteFieldFocused: Bool
        @State private var editorDate: Date?
        @State private var showingTimeToast = false
        @State private var timeToastMessage = ""
        @State private var showingSearchView = false
        @StateObject private var dataManager = DayNoteListDataManager()
        // Discard toast (voice too short / no speech)
        @State private var showDiscardToast = false
        @State private var discardToastMessage = ""
        @State private var undoDiscardRequested = false
        @State private var discardToastAutoHideWorkItem: DispatchWorkItem?

        // Talk Alarm recording

        private var validNotes: [DayNote] {
            dataManager.getValidNotes(from: dayNoteManager)
        }

        private var groupedPosts: [PostGroup] {
            dataManager.getGroupedPosts(from: validNotes)
        }

        var body: some View {
            NavigationStack {
                VStack(spacing: 0) {
                    // Quick note input at top
                    if showQuickNote {
                        QuickNoteInputView(
                            text: $quickNoteText,
                            isFocused: $isQuickNoteFieldFocused,
                            onSubmit: { addQuickNote() },
                            onDiscardToastChange: { isShowing, message in
                                discardToastMessage = message
                                showDiscardToast = isShowing
                                // schedule auto hide when showing
                                if isShowing {
                                    discardToastAutoHideWorkItem?.cancel()
                                    let work = DispatchWorkItem {
                                        withAnimation { showDiscardToast = false }
                                    }
                                    discardToastAutoHideWorkItem = work
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
                                } else {
                                    discardToastAutoHideWorkItem?.cancel()
                                    discardToastAutoHideWorkItem = nil
                                }
                            },
                            undoDiscardRequested: $undoDiscardRequested
                        )
                    }

                    if validNotes.isEmpty {
                        VStack(spacing: 16) {
                            Image(systemName: "note.text")
                                .font(.system(size: 64))
                                .foregroundColor(.secondary)

                            Text(NSLocalizedString("notes_no_notes_yet", comment: ""))
                                .font(.title2)
                                .foregroundColor(.secondary)

                            Text(NSLocalizedString("notes_tap_plus_create", comment: ""))
                                .font(.body)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 6) {
                                ForEach(Array(groupedPosts.enumerated()), id: \.element.id) { groupIndex, group in
                                    let showDateHeader = dataManager.shouldShowDateHeaderForGroup(
                                        group, at: groupIndex, in: groupedPosts
                                    )
                                    let showDaySeparator = dataManager.shouldShowDaySeparatorForGroup(
                                        group, at: groupIndex, in: groupedPosts
                                    )

                                    VStack(spacing: 0) {
                                        if group.isCompact {
                                            // Use compact view for grouped short posts
                                            CompactPostGroupComponent(
                                                group: group,
                                                showDateHeader: showDateHeader,
                                                onEdit: { note in
                                                    // Present edit sheet by setting the selected item
                                                    selectedNote = note
                                                },
                                                onDelete: { note in
                                                    dataManager.deleteNoteWithUndo(note, manager: dayNoteManager)
                                                },
                                                onTimeClick: { date in
                                                    let formatter = DateFormatter()
                                                    formatter.locale = languageManager.appLocale
                                                    formatter.dateStyle = .long
                                                    formatter.timeStyle = .medium
                                                    timeToastMessage = formatter.string(from: date)
                                                    showingTimeToast = true
                                                }
                                            )
                                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                                Button(role: .destructive) {
                                                    // Delete all notes in the group
                                                    for note in group.posts {
                                                        dataManager.deleteNoteWithUndo(note, manager: dayNoteManager)
                                                    }
                                                } label: {
                                                    Label("Delete Group", systemImage: "trash.fill")
                                                }
                                                .tint(.red)
                                            }
                                        } else {
                                            // Use regular view for single/long posts
                                            ForEach(Array(group.posts.enumerated()), id: \.element.id) { postIndex, note in
                                                DiaryCardContainer(
                                                    note: note,
                                                    showDateHeader: postIndex == 0 && showDateHeader,
                                                    onEdit: {
                                                        // Present edit sheet by setting the selected item
                                                        selectedNote = note
                                                    },
                                                    onDelete: {
                                                        dataManager.deleteNoteWithUndo(note, manager: dayNoteManager)
                                                    },
                                                    onTimeClick: { date in
                                                        let formatter = DateFormatter()
                                                        formatter.locale = Locale.current
                                                        formatter.dateStyle = .long
                                                        formatter.timeStyle = .medium
                                                        timeToastMessage = formatter.string(from: date)
                                                        showingTimeToast = true
                                                    }
                                                )
                                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                                    Button(role: .destructive) {
                                                        dataManager.deleteNoteWithUndo(note, manager: dayNoteManager)
                                                    } label: {
                                                        Label("Delete", systemImage: "trash.fill")
                                                    }
                                                    .tint(.red)
                                                }

                                                // Add spacing between individual posts in non-compact groups
                                                if postIndex < group.posts.count - 1 {
                                                    Color.clear.frame(height: 12)
                                                }
                                            }
                                        }

                                        // Show separator after the last note of a day (before next day's notes)
                                        if showDaySeparator {
                                            Divider()
                                                .background(Color(hex: "#E8E8E8"))
                                                .padding(.vertical, 8)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(Text("tab_notes"))
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showingSearchView = true
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 16) {
                        // Existing plus button
                        Button {
                            selectedNote = nil
                            isCreatingNew = true
                            editorDate = Date()
                            showingEditor = true
                        } label: {
                            Image(systemName: "plus")
                        }
                    }
                }
            }
            // New-note sheet
            .sheet(isPresented: $showingEditor) {
                DayNoteEditorView(
                    note: nil,
                    date: editorDate ?? Date()
                ) { note in
                    dayNoteManager.saveNote(note)
                }
                // Force a fresh instance for new-note creation
                .id(UUID())
            }
            // Edit-note sheet driven by the selected item to avoid race conditions
            .sheet(item: $selectedNote) { note in
                DayNoteEditorView(
                    note: note,
                    date: note.date
                ) { updated in
                    dayNoteManager.saveNote(updated)
                }
                .id(note.id)
            }
            .sheet(isPresented: $showingSearchView) {
                NoteSearchView()
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: DS.Layout.overlaySpacing) {
                    if dataManager.showDeleteToast {
                        DeleteToastView {
                            dataManager.undoDelete(manager: dayNoteManager)
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if showDiscardToast {
                        DeleteToastView(
                            message: discardToastMessage,
                            actionTitle: NSLocalizedString("notes_undo", comment: "")
                        ) {
                            // trigger undo in QuickNoteInputView
                            undoDiscardRequested = true
                            // hide toast
                            withAnimation { showDiscardToast = false }
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: 0.3), value: dataManager.showDeleteToast || showDiscardToast)
            }
            .toast(message: timeToastMessage, isShowing: $showingTimeToast)
            .onChange(of: showingEditor || selectedNote != nil || showingSearchView) { _, presented in
                onSheetPresentedChange(presented)
            }
            .onChange(of: deepLinkNoteID, initial: true) { _, id in
                guard let id else { return }
                deepLinkNoteID = nil
                // Preserve an active edit. Never choose the first note on the same day.
                guard !showingEditor, !showingSearchView, selectedNote == nil else { return }
                if let linked = dayNoteManager.loadNote(withId: id) {
                    selectedNote = linked
                } else {
                    timeToastMessage = NSLocalizedString("note.calendar.missing", comment: "")
                    showingTimeToast = true
                }
            }
            .onChange(of: deepLinkDate) {
                if let date = deepLinkDate {
                    editorDate = date
                    // If a note exists for the deep-linked date, open edit; else open new
                    if let note = dayNoteManager.notes(for: date).first {
                        selectedNote = note
                    } else {
                        selectedNote = nil
                        isCreatingNew = true
                        showingEditor = true
                    }
                    deepLinkDate = nil // 처리 후 리셋
                }
            }
            .onAppear {
                // Load notes to ensure UI is up to date
                _ = dayNoteManager.loadNotes()
            }
        }

        private func addQuickNote() {
            guard !quickNoteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

            let newNote = DayNote(
                id: UUID(),
                date: Date(),
                text: quickNoteText.trimmingCharacters(in: .whitespacesAndNewlines)
            )

            dayNoteManager.saveNote(newNote)
            quickNoteText = ""
            isQuickNoteFieldFocused = false
        }
    }

    #Preview {
        DayNoteListView(deepLinkDate: .constant(nil as Date?), deepLinkNoteID: .constant(nil))
            .environmentObject(ThemeManager())
    }
#endif
