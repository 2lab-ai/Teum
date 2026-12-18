import TeumCore
import TeumApple
import SwiftUI
#if !EXTENSION
#endif

struct MediaAttachmentsScrollComponent: View {
    let note: DayNote
    @State private var loadedImages: [UUID: UIImage] = [:]
    private var mediaAttachments: [MediaAttachment] {
        let ids = note.mediaAttachmentIds ?? note.mediaAttachments.map(\.id)
        return ids.compactMap { id in
            mediaManager.mediaAttachments[id] ?? note.mediaAttachments.first { $0.id == id }
        }
    }
    @EnvironmentObject private var mediaManager: MediaManager
    #if !EXTENSION
        @EnvironmentObject private var container: AppContainer
        @State private var showGallery = false
        @State private var selectedMediaId: UUID?
    #endif

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(mediaAttachments) { attachment in
                    MediaImageComponent(
                        attachment: attachment,
                        loadedImage: loadedImages[attachment.id]
                    ) {
                        #if !EXTENSION
                            selectedMediaId = attachment.id
                            var galleryNote = note
                            galleryNote.mediaAttachments = mediaAttachments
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

    private func loadImageIfNeeded(for attachment: MediaAttachment) {
        // Skip if already loaded
        guard loadedImages[attachment.id] == nil else { return }

        Task {
            if let image = await mediaManager.loadImage(
                for: attachment, preferredVersions: [.optimized, .thumbnail, .original]
            ) {
                await MainActor.run { loadedImages[attachment.id] = image }
                return
            }

            MonoLogger.userInterface.warning("Failed to load image for attachment: \(attachment.id)")
        }
    }
}
