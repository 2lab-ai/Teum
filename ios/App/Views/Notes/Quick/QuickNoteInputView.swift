import AVFoundation
import TeumCore
import TeumApple
import PhotosUI
import SwiftUI

struct QuickNoteInputView: View {
    // MARK: - Bindings

    @Binding var text: String
    @FocusState.Binding var isFocused: Bool
    @Binding var shouldStartRecording: Bool
    // Toast state bridging to parent
    var onDiscardToastChange: ((Bool, String) -> Void)?
    @Binding var undoDiscardRequested: Bool
    let onSubmit: () -> Void

    #if !EXTENSION

        // MARK: - Environment

        @EnvironmentObject private var dayNoteManager: DayNoteManager
        @EnvironmentObject private var mediaManager: MediaManager

        // MARK: - State

        @StateObject private var state = QuickNoteState()
        @StateObject private var audioService = AudioRecordingService.shared

        // MARK: - Modules

        private var audioModule: QuickNoteAudioModule {
            QuickNoteAudioModule(
                state: state,
                audioService: audioService,
                dayNoteManager: dayNoteManager,
                onDiscardToastChange: onDiscardToastChange
            )
        }

        private var mediaModule: QuickNoteMediaModule {
            QuickNoteMediaModule(
                state: state,
                mediaManager: mediaManager
            )
        }
    #endif

    // MARK: - Initialization

    init(
        text: Binding<String>,
        isFocused: FocusState<Bool>.Binding,
        shouldStartRecording: Binding<Bool> = .constant(false),
        onSubmit: @escaping () -> Void,
        onDiscardToastChange: ((Bool, String) -> Void)? = nil,
        undoDiscardRequested: Binding<Bool> = .constant(false)
    ) {
        _text = text
        _isFocused = isFocused
        _shouldStartRecording = shouldStartRecording
        self.onSubmit = onSubmit
        self.onDiscardToastChange = onDiscardToastChange
        _undoDiscardRequested = undoDiscardRequested
    }

    // MARK: - Body

    var body: some View {
        ZStack(alignment: .bottom) {
            mainContent
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color("backgroundPrimary"))
        #if !EXTENSION
            .animation(.easeInOut(duration: 0.3), value: state.isRecording)
            .modifier(QuickNoteAudioModifier(
                state: state,
                audioService: audioService,
                shouldStartRecording: $shouldStartRecording,
                audioModule: audioModule
            ))
            #if TEUM_CAPTURE && targetEnvironment(simulator)
            .onReceive(NotificationCenter.default.publisher(for: CaptureDemo.compose)) { event in
                if let draft = event.object as? String { state.text = draft }
                else { submitWithMedia() }
            }
            #endif
            .alert(Text(LocalizedStringKey(state.mediaError ?? "note.writeFailed")), isPresented: Binding(
                get: { state.mediaError != nil },
                set: { if !$0 { state.mediaError = nil } }
            )) {
                Button("button_ok", role: .cancel) { state.mediaError = nil }
            }
            .onChange(of: text, initial: true) { _, newValue in
                if !newValue.isEmpty || state.text.isEmpty { state.text = newValue }
            }
            .onChange(of: undoDiscardRequested) { _, newValue in
                guard newValue else { return }
                Task { await audioModule.commitPendingDiscard() }
                onDiscardToastChange?(false, "")
                // reset the trigger
                DispatchQueue.main.async { undoDiscardRequested = false }
            }
        #endif
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            inputContainer

            #if !EXTENSION
                // Media thumbnail strip
                if !state.selectedMedia.isEmpty {
                    QuickNoteMediaStrip(
                        mediaAttachments: state.selectedMedia
                    ) { mediaModule.removeMedia($0) }
                }
            #endif
        }
    }

    private var inputContainer: some View {
        HStack(spacing: 4) {
            #if !EXTENSION
                if state.isRecording || audioService.isRecording {
                    QuickNoteRecordingIndicator(
                        recordingPhase: state.isRecording ? state.recordingPhase : .recording,
                        recordingTime: audioService.recordingTime
                    ) {
                        Task { await RecordingIsland.shared.stopCurrent() }
                    }
                } else {
                    mediaControls

                    QuickNoteInputField(
                        text: $state.text,
                        isFocused: $isFocused,
                        hasMediaSelected: state.hasMediaSelected,
                        recordingPhase: state.recordingPhase,
                        onMicTap: {
                            Task { await audioModule.startRecording() }
                        },
                        onSubmit: submitWithMedia,
                        onImages: { mediaModule.append(.clipboard($0)) }
                    )
                }
            #else
                widgetTextInput
            #endif
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(inputBackground)
        // The bar is one line high. Larger text and symbols would overlap each other in it.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        #if !EXTENSION
            .disabled(state.isSaving || state.isProcessingMedia)
        #endif
    }

    #if !EXTENSION
        private var mediaControls: some View {
            HStack(spacing: 0) {
                PhotosPicker(
                    selection: $state.selectedPhotos,
                    maxSelectionCount: 10,
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    Image(systemName: "photo")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.primary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("note.addPhoto"))
                .onChange(of: state.selectedPhotos) { _, items in
                    if !items.isEmpty { mediaModule.append(.library(items)) }
                }
                if state.isProcessingMedia || state.isSaving {
                    ProgressView().frame(width: 44, height: 44)
                } else {
                    NoteImagePasteButton { mediaModule.append(.clipboard($0)) }
                }
            }
        }

        private func submitWithMedia() {
            Task {
                await mediaModule.submitWithMedia(
                    dayNoteManager: dayNoteManager,
                    onComplete: onSubmit
                )
            }
        }
    #else
        private var widgetTextInput: some View {
            HStack(spacing: 8) {
                TextField(NSLocalizedString("quick_note_placeholder", comment: ""), text: $text)
                    .focused($isFocused)
                    .font(.system(size: 16))
                    .onSubmit {
                        onSubmit()
                    }
                    .submitLabel(.done)

                if !text.isEmpty {
                    Button(action: onSubmit) {
                        Image(systemName: "arrow.up.circle.fill")
                            .foregroundColor(.primary)
                            .font(.system(size: 20))
                    }
                }
            }
        }
    #endif

    private var inputBackground: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Color("backgroundSecondary"))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(isFocused ? Color.primary : Color("borderColor"), lineWidth: 1)
            }
    }
}

// MARK: - Preview

#Preview {
    struct PreviewWrapper: View {
        @State var text = ""
        @FocusState var isFocused: Bool

        var body: some View {
            QuickNoteInputView(
                text: $text,
                isFocused: $isFocused,
                shouldStartRecording: .constant(false)
            ) {}
        }
    }

    return PreviewWrapper()
}
