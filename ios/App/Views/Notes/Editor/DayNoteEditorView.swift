import TeumCore
import TeumApple
#if !EXTENSION
#endif
import Combine
import PhotosUI
import SwiftUI

struct DayNoteEditorView: View {
    let note: DayNote?
    let date: Date
    let onSave: (DayNote) -> Void

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var languageManager: LanguageManager
    @EnvironmentObject var dayNoteManager: DayNoteManager
    @EnvironmentObject var container: AppContainer
    @StateObject private var audioRecordingService = AudioRecordingService.shared
    @StateObject private var voiceMemosImporter = VoiceMemosImporter.shared

    @State private var text: String = ""
    @State private var originalText: String = ""
    @State private var originalAudioFilePath: String?
    @State private var hasChanges = false
    @State private var showingDiscardAlert = false
    @State private var isInitialized = false
    @State private var audioFilePath: String?
    @State private var audioDuration: TimeInterval?
    @State private var showingImportError = false
    @FocusState private var isTextFieldFocused: Bool

    // Transcription coordinator and state
    @State private var transcriptionCoordinator: TranscriptionCoordinator?
    @State private var transcriptionState: TranscriptionState = .idle
    @State private var displayedTranscription: String?
    @State private var displayedLanguage: String?

    // Media handling states
    @State private var mediaAttachments: [MediaAttachment] = []
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var isSaving = false
    @State private var mediaError: String?
    @State private var isProcessingMedia = false
    @State private var originalMediaAttachmentIds: [UUID] = []
    @State private var saveHandler: EditorSaveHandler?

    #if !EXTENSION
        @EnvironmentObject var mediaManager: MediaManager
    #endif

    private var characterCount: Int {
        text.count
    }

    // Computed helpers to reduce type-checking complexity
    private var isTranscribingNow: Bool {
        switch transcriptionState {
        case .preparing, .transcribing:
            return true
        default:
            return false
        }
    }

    private var currentTranscriptionText: String? {
        transcriptionCoordinator?.text ?? displayedTranscription
    }

    private var currentDetectedLanguage: String? {
        transcriptionCoordinator?.detectedLanguage ?? displayedLanguage
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Date header
                EditorHeader(date: date, characterCount: characterCount)

                // Audio controls
                EditorAudioSection(
                    note: note,
                    audioFilePath: audioFilePath,
                    audioDuration: audioDuration,
                    transcribedText: currentTranscriptionText,
                    detectedLanguage: currentDetectedLanguage,
                    isTranscribing: isTranscribingNow,
                    onRetranscribe: retranscribeAudio
                )

                NoteTextInput(
                    text: $text, focused: $isTextFieldFocused, multiline: true,
                    onImages: { append(.clipboard($0)) }
                )
                .padding(.horizontal, 16)
                .frame(minHeight: 80, maxHeight: .infinity)
                .onChange(of: text) { _, _ in
                    if isInitialized { checkForChanges() }
                }
                if isProcessingMedia || isSaving { ProgressView().padding(8) }
                Divider()

                // Media attachments display
                EditorMediaSection(
                    mediaAttachments: $mediaAttachments,
                    onRemove: removeMediaAttachment
                )

                // Bottom toolbar
                EditorToolbar(
                    hasChanges: hasChanges,
                    onAudioRecorded: handleRecordingComplete,
                    onAudioImported: handleImportedAudio,
                    selectedPhotos: $selectedPhotos,
                    onImages: { append(.clipboard($0)) }
                )
                .disabled(isTranscribingNow)
                .onChange(of: selectedPhotos) { _, newItems in
                    if !newItems.isEmpty { append(.library(newItems)) }
                }
            }
            .disabled(isSaving || isProcessingMedia)
            .background(Color("backgroundPrimary"))
            .navigationTitle(note == nil ? Text("note.new") : Text("note.edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("button_cancel") {
                        if hasChanges {
                            showingDiscardAlert = true
                        } else {
                            dismiss()
                        }
                    }
                    .disabled(audioRecordingService.isRecording)
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("button_save") {
                        Task {
                            await saveNote()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(isSaving || isProcessingMedia || isTranscribingNow || audioRecordingService.isRecording ||
                        (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                            audioFilePath == nil && note?.hasAudioRecording != true && mediaAttachments.isEmpty))
                }
            }
            .alert("note.discard", isPresented: $showingDiscardAlert) {
                Button("note.discardAction", role: .destructive) {
                    mediaAttachments.forEach(NoteImageSource.remove)
                    dismiss()
                }
                Button("note.keepEditing", role: .cancel) {}
            }
            .alert(Text(LocalizedStringKey(mediaError ?? "note.writeFailed")), isPresented: Binding(
                get: { mediaError != nil }, set: { if !$0 { mediaError = nil } }
            )) {
                Button("button_ok", role: .cancel) { mediaError = nil }
            }
            .alert("Import Error", isPresented: $showingImportError) {
                Button("OK", role: .cancel) {}
            } message: {
                if let error = voiceMemosImporter.lastError {
                    Text(error.localizedDescription)
                }
            }
        }
        .interactiveDismissDisabled(hasChanges || isSaving || isProcessingMedia || audioRecordingService.isRecording)
        .disabled(isSaving || isProcessingMedia)
        .onAppear {
            guard !isInitialized else { return }
            setupInitialState()
            setupTranscriptionCoordinator()
        }
        .onDisappear {
            // Cancel ongoing transcription when view disappears
            transcriptionCoordinator?.cancel()
        }
        .onReceive(transcriptionCoordinator?.statePublisher ?? Just(TranscriptionState.idle).eraseToAnyPublisher()) { state in
            guard transcriptionState != state else { return }
            transcriptionState = state
            switch state {
            case .completed:
                displayedTranscription = transcriptionCoordinator?.text
                displayedLanguage = transcriptionCoordinator?.detectedLanguage
                if let result = displayedTranscription, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    text = result
                }
                checkForChanges()
            case .failed:
                mediaError = "transcription_failed"
            default:
                break
            }
        }
    }

    private func setupInitialState() {
        #if !EXTENSION
            // Initialize save handler with injected services
            if saveHandler == nil {
                saveHandler = EditorSaveHandler(dayNoteManager: dayNoteManager, mediaManager: mediaManager)
            }
        #endif

        if let existingNote = note {
            loadExistingNote(existingNote)
        } else {
            setupNewNote()
        }
        isInitialized = true
    }

    private func loadExistingNote(_ existingNote: DayNote) {
        text = existingNote.text
        originalText = existingNote.text

        #if !EXTENSION
            loadAudioData(from: existingNote)
            loadMediaData(from: existingNote)
        #endif

        // Transcription status will be managed by coordinator
        hasChanges = false
    }

    private func setupNewNote() {
        text = ""
        originalText = ""
        hasChanges = false
        isTextFieldFocused = true
    }

    #if !EXTENSION
        private func loadAudioData(from existingNote: DayNote) {
            guard let audioIds = existingNote.audioRecordingIds,
                  let firstAudioId = audioIds.first,
                  let recording = dayNoteManager
                  .audioRecordings(for: existingNote.id)
                  .first(where: { $0.id == firstAudioId }) else { return }

            saveHandler?.setCurrentAudioRecordingId(firstAudioId)

            let audioPath = StorageLocation.recordings().appendingPathComponent(recording.fileName)
            audioFilePath = audioPath.path
            originalAudioFilePath = audioPath.path
            audioDuration = recording.duration
            // Store existing transcription for display
            displayedTranscription = recording.transcription
            displayedLanguage = recording.transcriptionLanguage
        }

        private func loadMediaData(from existingNote: DayNote) {
            let ids = existingNote.mediaAttachmentIds ?? existingNote.mediaAttachments.map(\.id)
            mediaAttachments = ids.compactMap { id in
                mediaManager.mediaAttachments[id] ?? existingNote.mediaAttachments.first { $0.id == id }
            }
            originalMediaAttachmentIds = mediaAttachments.map(\.id)
        }
    #endif

    private func handleRecordingComplete(url: URL, duration: TimeInterval) async -> Bool {
        resetTranscription()
        audioFilePath = url.path
        audioDuration = duration
        if isInitialized {
            checkForChanges()
        }

        // A new take must not reuse the previous recording's filename.
        saveHandler?.setCurrentAudioRecordingId(nil)
        // Confirm both the note and this take before reporting success.
        guard let saved = await saveNote(),
              let audio = dayNoteManager.audioRecordings(for: saved.id).first(where: { $0.fileName == url.lastPathComponent })
        else { return false }

        // Saving dismisses the editor, so the saved take continues outside its view lifecycle.
        SavedVoiceTranscription.enqueue(url, note: saved, recording: audio, manager: dayNoteManager)
        return true
    }

    private func handleImportedAudio(_ importedAudio: ImportedAudio) {
        resetTranscription()
        saveHandler?.setCurrentAudioRecordingId(nil)
        audioFilePath = importedAudio.fileURL.path
        audioDuration = importedAudio.duration
        if isInitialized {
            checkForChanges()
        }

        startTranscription(language: nil)
    }

    private func setupTranscriptionCoordinator() {
        guard transcriptionCoordinator == nil else { return }
        transcriptionCoordinator = container.makeTranscriptionCoordinator()
    }

    private func resetTranscription() {
        transcriptionCoordinator?.cancel()
        transcriptionCoordinator = container.makeTranscriptionCoordinator()
        transcriptionState = .idle
        displayedTranscription = nil
        displayedLanguage = nil
    }

    private func retranscribeAudio(withLanguage language: String) {
        startTranscription(language: language)
    }

    private func startTranscription(language: String?) {
        guard !isTranscribingNow, let path = audioFilePath, let coordinator = transcriptionCoordinator else { return }
        Task { @MainActor in
            do {
                // Reopening the editor creates a fresh coordinator without a cached URL.
                // Completion arrives through statePublisher after start() returns.
                try await coordinator.start(url: URL(fileURLWithPath: path), forceLanguage: language)
            } catch {
                mediaError = "transcription_failed"
            }
        }
    }

    @discardableResult
    private func saveNote() async -> DayNote? {
        guard !isProcessingMedia, !isSaving else { return nil }
        isSaving = true
        defer { isSaving = false }
        do {
            guard let handler = saveHandler else {
                throw NSError(domain: "DayNoteEditor", code: 1, userInfo: [NSLocalizedDescriptionKey: "Save handler not initialized"])
            }
            let newNote = try await handler.saveNote(
                existingNote: note,
                date: date,
                text: text,
                audioFilePath: audioFilePath != originalAudioFilePath || transcriptionState == .completed ? audioFilePath : nil,
                audioDuration: audioDuration,
                transcribedText: currentTranscriptionText,
                detectedLanguage: transcriptionCoordinator?.detectedLanguage ?? displayedLanguage,
                transcriptionStatus: {
                    guard let st = transcriptionCoordinator?.state else { return nil }
                    switch st {
                    case .idle:
                        return nil
                    case .preparing, .transcribing:
                        return .processing
                    case .completed:
                        return .completed
                    case .failed:
                        return .failed
                    }
                }(),
                mediaAttachments: mediaAttachments
            )

            onSave(newNote)
            dismiss()
            return newNote
        } catch {
            mediaError = "note.writeFailed"
            return nil
        }
    }

    private func checkForChanges() {
        // Check if text has changed
        let textChanged = text != originalText

        // Check if audio has changed
        let audioChanged = audioFilePath != originalAudioFilePath

        // Check if media has changed
        #if !EXTENSION
            let currentMediaIds = Set(mediaAttachments.map(\.id))
            let originalMediaIds = Set(originalMediaAttachmentIds)
            let mediaChanged = currentMediaIds != originalMediaIds

            // Update hasChanges flag
            hasChanges = textChanged || audioChanged || mediaChanged || transcriptionState == .completed
        #else
            // Update hasChanges flag
            hasChanges = textChanged || audioChanged
        #endif
    }

    #if !EXTENSION
        private func removeMediaAttachment(_ attachment: MediaAttachment) {
            NoteImageSource.remove(attachment)
            withAnimation {
                mediaAttachments.removeAll { $0.id == attachment.id }
                checkForChanges()
            }
        }

        private func append(_ source: NoteImageSource) {
            guard !isProcessingMedia, !isSaving else { return }
            isProcessingMedia = true
            Task {
                defer {
                    isProcessingMedia = false
                    selectedPhotos = []
                }
                do {
                    let photos = try await source.stage()
                    mediaAttachments.append(contentsOf: photos)
                    checkForChanges()
                } catch { mediaError = "note.imageImportFailed" }
            }
        }
    #endif
}

// MARK: - Recording Indicator View

struct RecordingIndicatorView: View {
    let duration: TimeInterval
    @StateObject private var audioService = AudioRecordingService.shared
    @State private var isAnimating = false
    @EnvironmentObject var languageManager: LanguageManager

    private var formattedDuration: String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    var body: some View {
        #if !EXTENSION
            // Full version with waveform for main app
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    AudioLevelIndicator(audioLevel: audioService.audioLevel)

                    Text(NSLocalizedString("notes_recording", comment: ""))
                        .font(.headline)
                        .foregroundColor(.primary)

                    Spacer()

                    Text(formattedDuration)
                        .font(.system(.body, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal)
                .padding(.top)

                // Waveform visualization
                AudioWaveformView(
                    audioLevel: audioService.audioLevel,
                    duration: duration
                )
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
            .background(Color.primary.opacity(0.1))
            .cornerRadius(8)
            .onAppear {
                isAnimating = true
            }
        #else
            // Widget extension version - simple recording indicator
            HStack(spacing: 12) {
                Circle()
                    .fill(Color.primary)
                    .frame(width: 12, height: 12)
                    .scaleEffect(isAnimating ? 1.2 : 1.0)
                    .animation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true), value: isAnimating)

                Text(NSLocalizedString("notes_recording", comment: ""))
                    .font(.headline)
                    .foregroundColor(.primary)

                Spacer()

                Text(formattedDuration)
                    .font(.system(.body, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            .padding()
            .background(Color.primary.opacity(0.1))
            .cornerRadius(8)
            .onAppear {
                isAnimating = true
            }
        #endif
    }
}

// MARK: - Editable Media Thumbnail View

#if !EXTENSION
    struct EditableMediaThumbnailView: View {
        let attachment: MediaAttachment
        let onRemove: () -> Void
        @State private var thumbnail: UIImage?
        @EnvironmentObject private var mediaManager: MediaManager
        private let mediaCacheService = MediaCacheService.shared

        var body: some View {
            ZStack(alignment: .topTrailing) {
                if let thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 80, height: 80)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gray.opacity(0.3))
                        .overlay(
                            Image(systemName: "photo")
                                .foregroundColor(.gray)
                        )
                }

                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.white)
                        .background(Circle().fill(Color.black.opacity(0.6)))
                        .font(.system(size: 20))
                }
                .accessibilityLabel(Text("note.removePhoto"))
                .offset(x: 4, y: -4)
            }
            .onAppear {
                loadThumbnail()
            }
        }

        private func loadThumbnail() {
            mediaCacheService.getThumbnail(for: attachment.id.uuidString) { cachedImage in
                if let cachedImage {
                    thumbnail = cachedImage
                } else if let file = NoteImageSource.draftFile(attachment) {
                    thumbnail = UIImage(contentsOfFile: file.path)
                } else {
                    Task {
                        thumbnail = await mediaManager.loadImage(
                            for: attachment, preferredVersions: [.thumbnail, .optimized, .original]
                        )
                    }
                }
            }
        }
    }
#endif

// MARK: - Preview

struct DayNoteEditorView_Previews: PreviewProvider {
    static var previews: some View {
        DayNoteEditorView(
            note: nil,
            date: Date()
        ) { _ in }
    }
}
