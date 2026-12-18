import AVFoundation
import TeumCore
import TeumApple
import PhotosUI
import SwiftUI

/// Refactored QuickNoteInputView - Main orchestrator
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
        @State private var canPasteMedia: Bool = false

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
                mediaManager: mediaManager,
                mediaCacheService: MediaCacheService.shared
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
        .background(Color(.systemBackground))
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
            .onAppear { updateCanPasteMedia() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                mediaModule.checkPasteboardForMedia()
                updateCanPasteMedia()
            }
            .onChange(of: text) { _, newValue in
                state.text = newValue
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
                if state.isRecording {
                    QuickNoteRecordingIndicator(
                        recordingPhase: state.recordingPhase,
                        recordingTime: audioService.recordingTime
                    ) {
                        Task { await RecordingIsland.shared.stopCurrent() }
                    }
                } else {
                    plusIcon

                    QuickNoteInputField(
                        text: $state.text,
                        isFocused: $isFocused,
                        hasMediaSelected: state.hasMediaSelected,
                        recordingPhase: state.recordingPhase,
                        onMicTap: {
                            Task { await audioModule.startRecording() }
                        },
                        onSubmit: submitWithMedia
                    )
                }
            #else
                widgetTextInput
            #endif
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(inputBackground)
        #if !EXTENSION
            .contextMenu {
                if canPasteMedia {
                    Button {
                        mediaModule.pasteFromClipboard()
                        // Refresh the availability state after paste
                        updateCanPasteMedia()
                    } label: {
                        Label("Paste Media", systemImage: "doc.on.clipboard")
                    }
                }
            }
        #endif
    }

    private var plusIcon: some View {
        /*
         // Media picker button
         PhotosPicker(
             selection: $selectedPhotos,
             maxSelectionCount: 10,
             matching: .images,
             photoLibrary: .shared()
         ) {
             Image(systemName: "photo")
                 .font(.system(size: 20))
                 .foregroundColor(.blue)
         }
         */
        #if !EXTENSION
            PhotosPicker(
                selection: $state.selectedPhotos,
                maxSelectionCount: 10,
                matching: .images,
                photoLibrary: .shared()
            ) {
                Image(systemName: "plus.circle.fill")
                    .foregroundColor(.blue)
                    .font(.system(size: 20))
            }
            .onChange(of: state.selectedPhotos) { _, newItems in
                Task {
                    await mediaModule.processSelectedPhotos(newItems)
                }
            }
        #else
            Image(systemName: "plus.circle.fill")
                .foregroundColor(.gray)
                .font(.system(size: 20))
        #endif
    }

    #if !EXTENSION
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
                            .foregroundColor(.blue)
                            .font(.system(size: 20))
                    }
                }
            }
        }
    #endif

    private var inputBackground: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(Color(.systemGray6))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(backgroundStrokeColor, lineWidth: 1)
            )
    }

    private var backgroundStrokeColor: Color {
        #if !EXTENSION
            return isFocused || state.isRecording ? Color.blue : Color.clear
        #else
            return isFocused ? Color.blue : Color.clear
        #endif
    }
}

#if !EXTENSION
    private extension QuickNoteInputView {
        func updateCanPasteMedia() {
            let service = PasteboardService()
            guard service.hasImages() else { canPasteMedia = false; return }
            // Ensure at least one image is decodable to UIImage
            let items = service.extractImages()
            canPasteMedia = items.contains { UIImage(data: $0.data) != nil }
        }
    }
#endif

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
