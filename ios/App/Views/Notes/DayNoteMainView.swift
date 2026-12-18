import TeumApple
import TeumCore
import SwiftUI
#if !EXTENSION
#endif

/// Combines the list and calendar views in a segmented picker.
#if !EXTENSION
    struct DayNoteMainView: View {
        @State private var selection = 0
        @State private var quickNoteText = ""
        @FocusState private var isQuickNoteFieldFocused: Bool
        @EnvironmentObject var languageManager: LanguageManager
        @EnvironmentObject private var quickNoteManager: QuickNoteManager
        @Binding var deepLinkDate: Date?
        @Binding var deepLinkNoteID: UUID?
        @Binding var shouldOpenQuickNote: Bool
        @Binding var quickNoteTemplate: String?
        @Binding var shouldStartRecording: Bool

        // Test Quick Voice UI
        @State private var showQuickVoiceUITest = false
        // Discard toast state
        @State private var showDiscardToast = false
        @State private var discardToastMessage = ""
        @State private var undoDiscardRequested = false
        @State private var discardToastAutoHideWorkItem: DispatchWorkItem?
        /// Whether the notes tab is the one on screen. Leaving the app does not change it.
        @State private var isOnScreen = false
        /// Whether the list has a sheet (note editor, search) over the tab.
        @State private var isListSheetPresented = false

        var body: some View {
            NavigationStack {
                VStack(spacing: 0) {
                    // Using minimal version for simplicity
                    // Quick note input at top (always visible)
                    QuickNoteInputView(
                        text: $quickNoteText,
                        isFocused: $isQuickNoteFieldFocused,
                        shouldStartRecording: $shouldStartRecording,
                        onSubmit: { quickNoteSubmitted() },
                        onDiscardToastChange: { isShowing, message in
                            discardToastMessage = message
                            showDiscardToast = isShowing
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

                    Picker(NSLocalizedString("notes_mode", comment: ""), selection: $selection) {
                        Text(NSLocalizedString("tab_notes", comment: "")).tag(0)
                        Text(NSLocalizedString("tab_calendar", comment: "")).tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(12)
                    .id(languageManager.currentLanguage)

                    if selection == 0 {
                        DayNoteListView(showQuickNote: false, deepLinkDate: $deepLinkDate, deepLinkNoteID: $deepLinkNoteID) { presented in
                            isListSheetPresented = presented
                        }
                    } else {
                        DayNoteCalendarView(deepLinkDate: $deepLinkDate)
                    }
                }
                .navigationTitle(Text(NSLocalizedString("tab_notes", comment: "")))
                .background(Color("backgroundPrimary"))
                // .toolbar {
                //     ToolbarItem(placement: .navigationBarTrailing) {
                //         Button {
                //             showQuickVoiceUITest = true
                //         } label: {
                //             Label("Test Voice UI", systemImage: "waveform")
                //         }
                //         .accessibilityIdentifier("test_quick_voice_ui_button")
                //     }
                // }
            }
            .overlay(alignment: .bottom) {
                if showDiscardToast {
                    DeleteToastView(
                        message: discardToastMessage,
                        actionTitle: NSLocalizedString("notes_undo", comment: "")
                    ) {
                        undoDiscardRequested = true
                        withAnimation { showDiscardToast = false }
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .animation(.easeInOut(duration: 0.3), value: showDiscardToast)
                }
            }
            .onAppear {
                isOnScreen = true
                openQuickNoteIfRequested()
            }
            .onChange(of: deepLinkNoteID, initial: true) { _, id in
                if id != nil { selection = 0 }
            }
            #if TEUM_CAPTURE && targetEnvironment(simulator)
            .onReceive(NotificationCenter.default.publisher(for: CaptureDemo.calendar)) { _ in
                withAnimation { selection = 1 }
            }
            #endif
            .onDisappear { isOnScreen = false }
            // From another tab, `onAppear` takes the request once the tab is on screen; a field
            // that is not on screen yet cannot take the cursor.
            .onChange(of: shouldOpenQuickNote) { _, requested in
                if requested, isOnScreen { openQuickNoteIfRequested() }
            }
            .fullScreenCover(isPresented: $showQuickVoiceUITest) {
                QuickVoiceRecordingTestView()
            }
        }

        /// Puts the cursor in the quick-note input when a `teum://quicknote` link asked for it
        /// (`.prd/01-spec.md` A4). Runs when the notes tab appears, and when the request arrives
        /// while the tab is already on screen: the app was left on this tab and the widget brings
        /// it back, so the tab does not appear again. With a note editor or search sheet open the
        /// request is dropped: the input is hidden, and closing the editor would lose its edits.
        private func openQuickNoteIfRequested() {
            guard shouldOpenQuickNote else { return }
            guard !isListSheetPresented else {
                shouldOpenQuickNote = false
                return
            }
            if let templateId = quickNoteTemplate {
                if let template = quickNoteManager.getQuickNoteTemplates().first(where: { $0.id == templateId }) {
                    quickNoteText = template.prompt
                }
                quickNoteTemplate = nil
            }
            focusQuickNoteField(attemptsLeft: 20)
        }

        /// Asks for the cursor in the quick-note input every 0.1 s (for up to 2 s) until the input
        /// has it: a tab that is still sliding in refuses focus (iOS 26), and nothing asks again
        /// later. Each step first looks whether the previous request took.
        private func focusQuickNoteField(attemptsLeft: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                let done = isQuickNoteFieldFocused || attemptsLeft == 0
                guard !done, !shouldStartRecording, isOnScreen, !isListSheetPresented else {
                    shouldOpenQuickNote = false
                    return
                }
                isQuickNoteFieldFocused = true
                focusQuickNoteField(attemptsLeft: attemptsLeft - 1)
            }
        }

        /// The input has saved the note itself (`QuickNoteMediaModule.submitWithMedia` saves what
        /// was typed); this only clears what the tab passed down (a template's text) and takes the
        /// cursor away. Saving `quickNoteText` here too stored a second note holding the template.
        private func quickNoteSubmitted() {
            quickNoteText = ""
            isQuickNoteFieldFocused = false
        }
    }

    #Preview {
        DayNoteMainView(
            deepLinkDate: .constant(nil as Date?),
            deepLinkNoteID: .constant(nil),
            shouldOpenQuickNote: .constant(false),
            quickNoteTemplate: .constant(nil),
            shouldStartRecording: .constant(false)
        )
    }
#endif
