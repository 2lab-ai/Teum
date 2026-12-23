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
                        // With large text and the keyboard open this is taller than the room it has.
                        GeometryReader { proxy in
                            ScrollView {
                                VStack(spacing: 16) {
                                    Image(systemName: "square.and.pencil")
                                        .font(.system(size: 24, weight: .medium))
                                        .foregroundStyle(Color.primary)
                                        .frame(width: 58, height: 58)
                                        .background(Color("backgroundSecondary"), in: Circle())

                                    Text(NSLocalizedString("notes_no_notes_yet", comment: ""))
                                        .font(.title3.weight(.semibold))
                                        .foregroundStyle(Color.primary)
                                        .multilineTextAlignment(.center)

                                    Text(NSLocalizedString("notes_tap_plus_create", comment: ""))
                                        .font(.body)
                                        .foregroundColor(.secondary)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                            }
                            .scrollBounceBehavior(.basedOnSize)
                        }
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 6) {
                                ForEach(Array(groupedPosts.enumerated()), id: \.element.posts.first?.id) { groupIndex, group in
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
                                                    Label(NSLocalizedString("action_delete_group", comment: ""), systemImage: "trash.fill")
                                                }
                                                .tint(.secondary)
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
                                                        formatter.locale = languageManager.appLocale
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
                                                        Label("action_delete", systemImage: "trash.fill")
                                                    }
                                                    .tint(.secondary)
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
                                                .background(Color("borderColor"))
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
            .navigationBarTitleDisplayMode(.inline)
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
            .sheet(isPresented: $showingEditor, onDismiss: openPendingLink) {
                DayNoteEditorView(
                    note: nil,
                    date: editorDate ?? Date()
                ) { _ in }
            }
            // Edit-note sheet driven by the selected item to avoid race conditions
            .sheet(item: $selectedNote, onDismiss: openPendingLink) { note in
                DayNoteEditorView(
                    note: note,
                    date: note.date
                ) { _ in }
                .id(note.id)
            }
            .sheet(isPresented: $showingSearchView, onDismiss: openPendingLink) {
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
            .onChange(of: deepLinkNoteID, initial: true) { openPendingLink() }
            .onChange(of: deepLinkDate, initial: true) { openPendingLink() }
            .onAppear {
                _ = dayNoteManager.loadNotes()
            }
        }

        /// Defer incoming calendar links until any active editor or search
        /// finishes dismissing. An exact reference never falls back to a date.
        private func openPendingLink() {
            guard !showingEditor, !showingSearchView, selectedNote == nil else { return }
            if let id = deepLinkNoteID {
                deepLinkNoteID = nil
                deepLinkDate = nil
                if let linked = dayNoteManager.loadNote(withId: id) {
                    selectedNote = linked
                } else {
                    timeToastMessage = NSLocalizedString("note.calendar.missing", comment: "")
                    showingTimeToast = true
                }
                return
            }
            guard let date = deepLinkDate else { return }
            deepLinkDate = nil
            editorDate = date
            if let note = dayNoteManager.notes(for: date).first(where: { $0.isVisible }) {
                selectedNote = note
            } else {
                isCreatingNew = true
                showingEditor = true
            }
        }

        private func addQuickNote() {
            quickNoteText = ""
            isQuickNoteFieldFocused = false
        }
    }

    #Preview {
        DayNoteListView(deepLinkDate: .constant(nil as Date?), deepLinkNoteID: .constant(nil))
            .environmentObject(ThemeManager())
    }
#endif
