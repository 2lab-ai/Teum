import TeumCore
import TeumApple
import PhotosUI
import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

#if !EXTENSION
    /// Media handling module for photos and clipboard
    struct QuickNoteMediaModule {
        @ObservedObject var state: QuickNoteState
        let mediaManager: MediaManager
        let mediaCacheService: MediaCacheService

        // MARK: - Photo Processing

        func processSelectedPhotos(_ items: [PhotosPickerItem]) async {
            guard !items.isEmpty else { return }

            await MainActor.run {
                state.isProcessingMedia = true
            }

            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let uiImage = UIImage(data: data)
                {
                    // Create temporary attachment
                    let tempURL = FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString + ".jpg")
                    if let jpegData = uiImage.jpegData(compressionQuality: 0.8) {
                        try? jpegData.write(to: tempURL)

                        let attachment = MediaAttachment(
                            id: UUID(),
                            noteId: UUID(), // Will be updated when note is created
                            type: .image,
                            originalFileName: tempURL.lastPathComponent,
                            fileSize: Int64(jpegData.count),
                            width: Int(uiImage.size.width),
                            height: Int(uiImage.size.height),
                            textOverlay: nil,
                            displayOrder: state.selectedMedia.count,
                            processingStatus: .completed,
                            localPath: tempURL.path
                        )

                        await MainActor.run {
                            withAnimation {
                                state.selectedMedia.append(attachment)
                            }
                        }

                        // Cache thumbnail
                        if let thumbnail = mediaCacheService.generateOptimizedThumbnail(from: uiImage) {
                            mediaCacheService.cacheThumbnail(thumbnail, for: attachment.id.uuidString)
                        }
                    }
                }
            }

            await MainActor.run {
                state.isProcessingMedia = false
                state.selectedPhotos = []
            }
        }

        // MARK: - Clipboard Handling

        func checkPasteboardForMedia() {
            // Avoid re-processing the same pasteboard contents
            let currentChangeCount = UIPasteboard.general.changeCount
            guard currentChangeCount != state.lastPasteboardChangeCount else { return }
            state.lastPasteboardChangeCount = currentChangeCount

            let service = PasteboardService()
            guard service.hasImages() else { return }
            appendImagesFromPasteboard(using: service)
        }

        /// Explicit paste action (used by context menu)
        func pasteFromClipboard() {
            let service = PasteboardService()
            guard service.hasImages() else { return }
            appendImagesFromPasteboard(using: service)
        }

        private func appendImagesFromPasteboard(using service: PasteboardService) {
            let items = service.extractImages()
            guard !items.isEmpty else { return }

            for item in items {
                // Attempt to decode to UIImage for sizing/thumbnail; fallback to skip if unsupported
                guard let image = UIImage(data: item.data) else {
                    MonoLogger.general.warning("Clipboard image data could not be decoded; possibly unsupported format")
                    continue
                }

                // Save to a temporary file (keep suggested filename when available)
                let fileName = item.fileName ?? UUID().uuidString + ".jpg"
                let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
                do {
                    try item.data.write(to: tempURL)
                } catch {
                    MonoLogger.general.error("Failed to write pasted image to temp: \(error.localizedDescription)")
                    continue
                }

                let attachment = MediaAttachment(
                    id: UUID(),
                    noteId: UUID(), // Will be updated when note is created
                    type: .image,
                    originalFileName: fileName,
                    fileSize: Int64(item.data.count),
                    width: Int(image.size.width),
                    height: Int(image.size.height),
                    textOverlay: nil,
                    displayOrder: state.selectedMedia.count,
                    processingStatus: .completed,
                    localPath: tempURL.path
                )

                withAnimation { state.selectedMedia.append(attachment) }

                if let thumbnail = mediaCacheService.generateOptimizedThumbnail(from: image) {
                    mediaCacheService.cacheThumbnail(thumbnail, for: attachment.id.uuidString)
                }
            }
        }

        // MARK: - Media Removal

        func removeMedia(_ attachment: MediaAttachment) {
            withAnimation {
                state.selectedMedia.removeAll { $0.id == attachment.id }
            }
        }

        // MARK: - Submission

        func submitWithMedia(
            dayNoteManager: DayNoteManager,
            onComplete: @escaping () -> Void
        ) async {
            if !state.selectedMedia.isEmpty || !state.text.isEmpty {
                // Create note ID first
                let noteId = UUID()

                // Process and save media attachments using MediaManager
                var savedAttachmentIds: [UUID] = []

                for attachment in state.selectedMedia {
                    // If we have image data from pasteboard or photo picker
                    if let localPath = attachment.localPath,
                       let imageData = try? Data(contentsOf: URL(fileURLWithPath: localPath)),
                       let uiImage = UIImage(data: imageData)
                    {
                        // Use MediaManager to properly save the image
                        // This creates the MediaAttachment record and saves all versions
                        if let savedAttachment = try? await mediaManager
                            .addImageAttachment(to: noteId, image: uiImage)
                        {
                            savedAttachmentIds.append(savedAttachment.id)
                        }
                    }
                }

                // Create note with media attachment IDs
                let noteText = state.text.isEmpty ? "" : state.text
                let newNote = DayNote(
                    id: noteId,
                    date: Date(),
                    text: noteText,
                    mediaAttachmentIds: savedAttachmentIds.isEmpty ? nil : savedAttachmentIds
                )

                // Save the note
                await MainActor.run {
                    dayNoteManager.saveNote(newNote)

                    // Clear state
                    state.reset()
                    onComplete()
                }
            } else {
                await MainActor.run {
                    onComplete()
                }
            }
        }
    }
#endif
