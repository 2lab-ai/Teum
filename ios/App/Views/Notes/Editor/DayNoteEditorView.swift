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
    @State private var isRecording = false
    @State private var hasChanges = false
    @State private var showingDiscardAlert = false
    @State private var isInitialized = false
    @State private var audioFilePath: String?
    @State private var audioDuration: TimeInterval?
    @State private var showingImportError = false
    @State private var showingRetranscribeMenu = false
    @FocusState private var isTextFieldFocused: Bool

    // Transcription coordinator and state
    @State private var transcriptionCoordinator: TranscriptionCoordinator?
    @State private var displayedTranscription: String?
    @State private var displayedLanguage: String?

    // Media handling states
    @State private var mediaAttachments: [MediaAttachment] = []
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var isProcessingMedia = false
    @State private var originalMediaAttachmentIds: [UUID] = []
    @State private var saveHandler: EditorSaveHandler?

    #if !EXTENSION
        @EnvironmentObject var mediaManager: MediaManager
        private let mediaCacheService = MediaCacheService.shared
    #endif

    private var characterCount: Int {
        text.count
    }

    // Computed helpers to reduce type-checking complexity
    private var isTranscribingNow: Bool {
        guard let state = transcriptionCoordinator?.state else { return false }
        switch state {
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

                // Text editor
                ScrollView {
                    TextEditor(text: $text)
                        .focused($isTextFieldFocused)
                        .padding(.horizontal)
                        .frame(minHeight: 200)
                        .onChange(of: text) { _, _ in
                            if isInitialized {
                                checkForChanges()
                            }
                        }
                }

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
                    selectedPhotos: $selectedPhotos
                )
                .onChange(of: selectedPhotos) { _, newItems in
                    Task {
                        await processSelectedPhotos(newItems)
                    }
                }
            }
            .navigationTitle(note == nil ? "New Note" : "Edit Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        if hasChanges {
                            showingDiscardAlert = true
                        } else {
                            dismiss()
                        }
                    }
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        Task {
                            await saveNote()
                        }
                    }
                    .disabled(text.isEmpty && audioFilePath == nil)
                }
            }
            .alert("Discard Changes?", isPresented: $showingDiscardAlert) {
                Button("Discard", role: .destructive) {
                    dismiss()
                }
                Button("Keep Editing", role: .cancel) {}
            } message: {
                Text("You have unsaved changes. Do you want to discard them?")
            }
            .alert("Import Error", isPresented: $showingImportError) {
                Button("OK", role: .cancel) {}
            } message: {
                if let error = voiceMemosImporter.lastError {
                    Text(error.localizedDescription)
                }
            }
        }
        .onAppear {
            setupInitialState()
            setupTranscriptionCoordinator()
        }
        .onDisappear {
            // Cancel ongoing transcription when view disappears
            transcriptionCoordinator?.cancel()
        }
        .onReceive(transcriptionCoordinator?.textPublisher ?? Just<String?>(nil).eraseToAnyPublisher()) { newText in
            if let text = newText {
                displayedTranscription = text
                if isInitialized {
                    checkForChanges()
                }
            }
        }
        .onReceive(transcriptionCoordinator?.detectedLanguagePublisher ?? Just<String?>(nil).eraseToAnyPublisher()) { newLanguage in
            if let language = newLanguage {
                displayedLanguage = language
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
            if let mediaIds = existingNote.mediaAttachmentIds {
                originalMediaAttachmentIds = mediaIds
                mediaAttachments = mediaManager.getAttachments(for: existingNote.id)
            }
        }
    #endif

    private func handleRecordingComplete(url: URL, duration: TimeInterval) async -> Bool {
        // Save audio metadata immediately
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
        audioFilePath = importedAudio.fileURL.path
        audioDuration = importedAudio.duration
        if isInitialized {
            checkForChanges()
        }

        // Start transcription using coordinator
        Task { @MainActor in
            do {
                try await transcriptionCoordinator?.start(url: importedAudio.fileURL, forceLanguage: nil)

                // Update displayed transcription when complete
                if transcriptionCoordinator?.state == .completed {
                    displayedTranscription = transcriptionCoordinator?.text
                    displayedLanguage = transcriptionCoordinator?.detectedLanguage
                }
            } catch {
                MonoLogger.userInterface.error("❌ Transcription failed: \(error.localizedDescription)")
            }
        }
    }

    // Setup transcription coordinator
    private func setupTranscriptionCoordinator() {
        guard transcriptionCoordinator == nil else { return }
        transcriptionCoordinator = container.makeTranscriptionCoordinator()
    }

    // Removed legacy compatibility mapper; use direct state checks where needed

    private func retranscribeAudio(withLanguage language: String) {
        Task { @MainActor in
            do {
                try await transcriptionCoordinator?.retranscribe(language: language)

                // Update displayed transcription and save when complete
                if transcriptionCoordinator?.state == .completed {
                    displayedTranscription = transcriptionCoordinator?.text
                    displayedLanguage = transcriptionCoordinator?.detectedLanguage
                    await saveNote()
                }
            } catch {
                MonoLogger.userInterface.error("❌ Retranscription failed: \(error.localizedDescription)")
            }
        }
    }

    @discardableResult
    private func saveNote() async -> DayNote? {
        do {
            guard let handler = saveHandler else {
                throw NSError(domain: "DayNoteEditor", code: 1, userInfo: [NSLocalizedDescriptionKey: "Save handler not initialized"])
            }
            let newNote = try await handler.saveNote(
                existingNote: note,
                date: date,
                text: text,
                audioFilePath: audioFilePath,
                audioDuration: audioDuration,
                transcribedText: transcriptionCoordinator?.text ?? displayedTranscription,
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
            // Log the error
            MonoLogger.userInterface.error("❌ Failed to save note: \(error.localizedDescription)")

            // Show user-friendly error message
            // Note: You may want to add an @State variable for showing an alert
            // For now, we'll still save the note with basic data to prevent data loss
            let fallbackNote = DayNote(
                id: note?.id ?? UUID(),
                date: date,
                text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                audioRecordingIds: note?.audioRecordingIds, // Keep existing audio
                transcriptionStatus: note?.transcriptionStatus,
                mediaAttachmentIds: note?.mediaAttachmentIds // Keep existing media
            )

            onSave(fallbackNote)
            dismiss()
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
            hasChanges = textChanged || audioChanged || mediaChanged
        #else
            // Update hasChanges flag
            hasChanges = textChanged || audioChanged
        #endif
    }

    #if !EXTENSION
        private func removeMediaAttachment(_ attachment: MediaAttachment) {
            withAnimation {
                mediaAttachments.removeAll { $0.id == attachment.id }
                checkForChanges()
            }
        }

        private func processSelectedPhotos(_ items: [PhotosPickerItem]) async {
            guard !items.isEmpty else { return }

            await MainActor.run {
                isProcessingMedia = true
            }

            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let uiImage = UIImage(data: data)
                {
                    // Create temporary attachment
                    let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
                    if let jpegData = uiImage.jpegData(compressionQuality: 0.8) {
                        try? jpegData.write(to: tempURL)

                        let attachment = MediaAttachment(
                            id: UUID(),
                            noteId: note?.id ?? UUID(),
                            type: .image,
                            originalFileName: tempURL.lastPathComponent,
                            fileSize: Int64(jpegData.count),
                            width: Int(uiImage.size.width),
                            height: Int(uiImage.size.height),
                            textOverlay: nil,
                            displayOrder: mediaAttachments.count,
                            processingStatus: .completed,
                            localPath: tempURL.path
                        )

                        await MainActor.run {
                            mediaAttachments.append(attachment)
                            checkForChanges()
                        }

                        // Cache thumbnail
                        if let thumbnail = mediaCacheService.generateOptimizedThumbnail(from: uiImage) {
                            mediaCacheService.cacheThumbnail(thumbnail, for: attachment.id.uuidString)
                        }
                    }
                }
            }

            await MainActor.run {
                isProcessingMedia = false
                selectedPhotos = []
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
                        .foregroundColor(.red)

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
            .background(Color.red.opacity(0.1))
            .cornerRadius(8)
            .onAppear {
                isAnimating = true
            }
        #else
            // Widget extension version - simple recording indicator
            HStack(spacing: 12) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 12, height: 12)
                    .scaleEffect(isAnimating ? 1.2 : 1.0)
                    .animation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true), value: isAnimating)

                Text(NSLocalizedString("notes_recording", comment: ""))
                    .font(.headline)
                    .foregroundColor(.red)

                Spacer()

                Text(formattedDuration)
                    .font(.system(.body, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            .padding()
            .background(Color.red.opacity(0.1))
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
                .offset(x: 4, y: -4)
            }
            .onAppear {
                loadThumbnail()
            }
        }

        private func loadThumbnail() {
            // Try cache first
            mediaCacheService.getThumbnail(for: attachment.id.uuidString) { cachedImage in
                if let cachedImage {
                    thumbnail = cachedImage
                    return
                }
            }

            // Try to load from MediaManager
            Task {
                // First try thumbnail, then optimized, then original
                if let url = mediaManager.getMediaURL(for: attachment, version: .thumbnail) ??
                    mediaManager.getMediaURL(for: attachment, version: .optimized) ??
                    mediaManager.getMediaURL(for: attachment, version: .original)
                {
                    if let imageData = try? Data(contentsOf: url),
                       let image = UIImage(data: imageData)
                    {
                        await MainActor.run {
                            thumbnail = image
                            // Cache the thumbnail for future use
                            if let thumbnailImage = mediaCacheService.generateOptimizedThumbnail(from: image) {
                                mediaCacheService.cacheThumbnail(thumbnailImage, for: attachment.id.uuidString)
                            }
                        }
                    }
                } else if let localPath = attachment.localPath {
                    // Load from local path if it's a new attachment
                    if let imageData = try? Data(contentsOf: URL(fileURLWithPath: localPath)),
                       let image = UIImage(data: imageData)
                    {
                        await MainActor.run {
                            thumbnail = image
                            // Cache the thumbnail for future use
                            if let thumbnailImage = mediaCacheService.generateOptimizedThumbnail(from: image) {
                                mediaCacheService.cacheThumbnail(thumbnailImage, for: attachment.id.uuidString)
                            }
                        }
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
