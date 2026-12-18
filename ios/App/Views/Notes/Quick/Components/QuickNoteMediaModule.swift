#if !EXTENSION
import ImageIO
import PhotosUI
import TeumApple
import TeumCore
import SwiftUI
import UniformTypeIdentifiers

/// Photos and native paste both enter the same draft. The import either
/// produces all requested previews, or leaves the existing draft unchanged.
enum NoteImageSource {
    case clipboard([NSItemProvider])
    case library([PhotosPickerItem])

    private func bytes(_ provider: NSItemProvider) async throws -> Data {
        if let type = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .image) == true }) {
            let data: Data? = await withCheckedContinuation { continuation in
                provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in
                    continuation.resume(returning: data)
                }
            }
            if let data, CGImageSourceCreateWithData(data as CFData, nil) != nil { return data }
        }
        if provider.canLoadObject(ofClass: UIImage.self) {
            let encoded: Data? = await withCheckedContinuation { continuation in
                provider.loadObject(ofClass: UIImage.self) { object, _ in
                    continuation.resume(returning: (object as? UIImage)?.pngData())
                }
            }
            if let encoded { return encoded }
        }
        throw CocoaError(.fileReadCorruptFile)
    }

    func stage() async throws -> [MediaAttachment] {
        var drafts: [MediaAttachment] = []
        do {
            switch self {
            case .clipboard(let providers):
                for provider in providers {
                    try Task.checkCancellation()
                    drafts.append(try Self.makeDraft(try await bytes(provider)))
                }
            case .library(let items):
                for item in items {
                    try Task.checkCancellation()
                    guard let data = try await item.loadTransferable(type: Data.self) else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    drafts.append(try Self.makeDraft(data))
                }
            }
            guard !drafts.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            return drafts
        } catch {
            drafts.forEach(Self.remove)
            throw error
        }
    }

    private static func url(_ id: UUID) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("TeumPhoto-\(id.uuidString)")
    }

    private static func makeDraft(_ data: Data) throws -> MediaAttachment {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 240
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let id = UUID()
        let file = url(id)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        MediaCacheService.shared.cacheThumbnail(UIImage(cgImage: image), for: id.uuidString)
        return MediaAttachment(
            id: id, noteId: UUID(), type: .image, originalFileName: file.lastPathComponent,
            fileSize: Int64(data.count), localPath: file.path
        )
    }

    static func draftFile(_ attachment: MediaAttachment) -> URL? {
        let file = url(attachment.id)
        return attachment.localPath == file.path ? file : nil
    }

    static func remove(_ attachment: MediaAttachment) {
        guard let file = draftFile(attachment) else { return }
        try? FileManager.default.removeItem(at: file)
        MediaCacheService.shared.removeFromCache(mediaId: attachment.id.uuidString)
    }

    /// Only a successfully committed note owns the new media records. On a
    /// failed write roll back that attempt, retaining the source files for retry.
    @MainActor
    static func save(_ note: DayNote, drafts: [MediaAttachment], manager: MediaManager,
                     notes: DayNoteManager, original: DayNote? = nil) async throws -> DayNote {
        var updated = note
        var ids: [UUID] = []
        var created: [MediaAttachment] = []
        do {
            for draft in drafts {
                if let url = draftFile(draft) {
                    let image = try await manager.addImageAttachment(
                        to: note.id, originalData: Data(contentsOf: url, options: .mappedIfSafe), displayOrder: ids.count
                    )
                    created.append(image)
                    ids.append(image.id)
                } else {
                    ids.append(draft.id)
                }
            }
            // Never silently drop a reference whose bytes are still downloading.
            for id in original?.mediaAttachmentIds ?? [] where manager.mediaAttachments[id] == nil && !ids.contains(id) {
                if original?.mediaAttachments.contains(where: { $0.id == id }) != true { ids.append(id) }
            }
            updated.mediaAttachmentIds = ids.isEmpty ? nil : ids
            updated.mediaAttachments = updated.mediaAttachments.filter { ids.contains($0.id) }
            guard updated.hasContent, notes.saveNote(updated) else { throw CocoaError(.fileWriteUnknown) }
        } catch {
            for item in created { manager.deleteAttachment(item) }
            throw error
        }
        drafts.forEach(remove)
        return updated
    }
}

@MainActor
struct QuickNoteMediaModule {
    let state: QuickNoteState
    let mediaManager: MediaManager

    func append(_ source: NoteImageSource) {
        guard !state.isProcessingMedia, !state.isSaving else { return }
        state.isProcessingMedia = true
        Task {
            defer { state.isProcessingMedia = false; state.selectedPhotos = [] }
            do {
                let images = try await source.stage()
                withAnimation { state.selectedMedia.append(contentsOf: images) }
                #if TEUM_CAPTURE && targetEnvironment(simulator)
                    if case .clipboard = source { NotePasteProbe.didPaste = true }
                #endif
            } catch { state.mediaError = "note.imageImportFailed" }
        }
    }

    func removeMedia(_ attachment: MediaAttachment) {
        guard !state.isSaving else { return }
        NoteImageSource.remove(attachment)
        withAnimation { state.selectedMedia.removeAll { $0.id == attachment.id } }
    }

    func submitWithMedia(dayNoteManager: DayNoteManager, onComplete: @escaping () -> Void) async {
        let text = state.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !state.isSaving, !state.isProcessingMedia, !text.isEmpty || state.hasMediaSelected else { return }
        state.isSaving = true
        defer { state.isSaving = false }
        do {
            _ = try await NoteImageSource.save(
                DayNote(text: text), drafts: state.selectedMedia, manager: mediaManager, notes: dayNoteManager
            )
            state.text = ""
            state.selectedMedia.removeAll()
            state.selectedPhotos.removeAll()
            onComplete()
        } catch { state.mediaError = "note.writeFailed" }
    }
}
#endif
