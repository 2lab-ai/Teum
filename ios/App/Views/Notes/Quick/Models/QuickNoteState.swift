import TeumCore
import Foundation
import TeumApple
import PhotosUI
import SwiftUI

#if !EXTENSION
    /// Shared state model for QuickNote components
    @MainActor
    class QuickNoteState: ObservableObject {
        // MARK: - Text State

        @Published var text: String = ""

        // MARK: - Audio State

        @Published var isRecording: Bool = false
        @Published var recordingPhase: RecordingPhase = .idle
        @Published var showingPermissionDenied: Bool = false
        @Published var showingRecordingError = false
        @Published var audioRecordingId: UUID?
        @Published var recordingDuration: TimeInterval = 0
        @Published var isAnimating: Bool = false
        @Published var transcriptionTask: Task<Void, Never>?

        // MARK: - Media State

        @Published var selectedMedia: [MediaAttachment] = []
        @Published var selectedPhotos: [PhotosPickerItem] = []
        @Published var isProcessingMedia: Bool = false
        @Published var isSaving = false
        @Published var mediaError: String?

        // MARK: - Discard Toast / Pending Recording (short + no-speech)

        struct PendingRecording: Equatable {
            let id: UUID
            let fileURL: URL
            let fileName: String
            let duration: TimeInterval
            let fileSize: Int64
            let createdAt: Date
        }

        @Published var showDiscardToast: Bool = false
        @Published var discardToastMessage: String = ""
        var pendingDiscard: PendingRecording?

        // MARK: - Computed Properties

        var hasContent: Bool {
            !text.isEmpty || !selectedMedia.isEmpty
        }

        var hasMediaSelected: Bool {
            !selectedMedia.isEmpty
        }

        // MARK: - Methods

        func reset() {
            text = ""
            selectedMedia = []
            selectedPhotos = []
            isProcessingMedia = false
            mediaError = nil
            audioRecordingId = nil
            transcriptionTask?.cancel()
            transcriptionTask = nil
            showDiscardToast = false
            discardToastMessage = ""
            pendingDiscard = nil
        }

        func clearAudioState() {
            recordingPhase = .idle
            isRecording = false
            isAnimating = false
            audioRecordingId = nil
        }
    }
#endif
