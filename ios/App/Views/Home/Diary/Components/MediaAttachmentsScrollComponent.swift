import TeumCore
import TeumApple
import SwiftUI
#if !EXTENSION
#endif

struct MediaAttachmentsScrollComponent: View {
    let note: DayNote
    @State private var loadedImages: [UUID: UIImage] = [:]
    @State private var mediaAttachments: [MediaAttachment] = []
    @EnvironmentObject private var mediaManager: MediaManager
    #if !EXTENSION
        @EnvironmentObject private var container: AppContainer
        @State private var showGallery = false
        @State private var selectedMediaId: UUID?
    #endif

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(mediaAttachments.sorted { $0.displayOrder < $1.displayOrder }) { attachment in
                    MediaImageComponent(
                        attachment: attachment,
                        loadedImage: loadedImages[attachment.id]
                    ) {
                        #if !EXTENSION
                            selectedMediaId = attachment.id
                            // Build a lightweight DayNote carrying attachments for loading into the gallery service
                            var galleryNote = DayNote(id: note.id, date: note.date, text: note.text,
                                                      audioRecordingIds: note.audioRecordingIds,
                                                      transcriptionStatus: note.transcriptionStatus,
                                                      mediaAttachmentIds: note.mediaAttachmentIds,
                                                      mediaAttachments: mediaAttachments)
                            // Ensure ordering
                            galleryNote.mediaAttachments = mediaAttachments.sorted { $0.displayOrder < $1.displayOrder }
                            container.mediaApplicationService.loadMediaForNote(galleryNote)
                            showGallery = true
                        #endif
                    }
                    .onAppear {
                        loadImageIfNeeded(for: attachment)
                    }
                    .onDisappear {
                        mediaManager.cancelImageLoads(for: attachment.id)
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        .frame(height: 200) // Fixed height for image display
        .onAppear {
            loadMediaAttachments()
        }
        .onDisappear {
            // Release loaded images to conserve memory when list disappears
            loadedImages.removeAll()
        }
        #if !EXTENSION
        .fullScreenCover(isPresented: $showGallery) {
                MediaGalleryView(
                    mediaService: container.mediaApplicationService,
                    selectedMediaId: $selectedMediaId,
                    noteId: note.id
                ) { _ in }
            }
        #endif
    }

    private func loadMediaAttachments() {
        // First try to use the embedded media attachments if available
        if !note.mediaAttachments.isEmpty {
            mediaAttachments = note.mediaAttachments
        } else {
            // Otherwise, load from MediaManager using the note ID
            mediaAttachments = mediaManager.getAttachments(for: note.id)
        }
    }

    private func loadImageIfNeeded(for attachment: MediaAttachment) {
        // Skip if already loaded
        guard loadedImages[attachment.id] == nil else { return }

        Task {
            var imageLoaded = false

            // Try to load using MediaManager first (preferred method)
            // Prefer thumbnail, then optimized, then original (strip performance)
            if let image = await mediaManager.loadImage(
                for: attachment,
                preferredVersions: [.thumbnail, .optimized, .original]
            ) {
                await MainActor.run { loadedImages[attachment.id] = image }
                imageLoaded = true
            }

            if imageLoaded { return }

            // Fallback: Try to load from localPath if available (for unsaved attachments)
            if let localPath = attachment.localPath {
                let url = URL(fileURLWithPath: localPath)
                if let imageData = try? Data(contentsOf: url),
                   let image = UIImage(data: imageData)
                {
                    await MainActor.run {
                        loadedImages[attachment.id] = image
                    }
                    return
                }
            }

            // Additional fallback: Try using the media file path lookup by ID
            if let url = mediaManager.getMediaFilePath(for: attachment.id) {
                if let imageData = try? Data(contentsOf: url),
                   let image = UIImage(data: imageData)
                {
                    await MainActor.run {
                        loadedImages[attachment.id] = image
                    }
                    return
                }
            }

            // Log failure for debugging (no legacy filename guesses)
            MonoLogger.userInterface.warning("Failed to load image for attachment: \(attachment.id)")
        }
    }
}
