#if TEUM_CAPTURE && targetEnvironment(simulator) && !EXTENSION
import TeumApple
import TeumCore
import UIKit
import UniformTypeIdentifiers

/// Runs only in the disposable demo simulator. Exercise the same responder
/// and draft as the keyboard paste action, then reload from the disk index.
@MainActor
enum NotePasteProbe {
    static var didPaste = false
    private static var expected: Data?

    private static func field(in view: UIView) -> NoteTextField? {
        guard !view.isHidden, view.alpha > 0 else { return nil }
        if let input = view as? NoteTextField, input.window != nil { return input }
        for subview in view.subviews {
            if let match = field(in: subview) { return match }
        }
        return nil
    }

    static func paste(_ image: UIImage) async throws {
        guard ProcessInfo.processInfo.arguments.contains("--teum-capture"),
              let bytes = image.pngData() else { throw CocoaError(.fileReadCorruptFile) }
        var input: NoteTextField?
        for _ in 0..<100 {
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                for window in scene.windows where window.isKeyWindow {
                    input = field(in: window)
                    if input != nil { break }
                }
                if input != nil { break }
            }
            if input != nil { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard let input else { throw CocoaError(.fileNoSuchFile) }
        didPaste = false
        expected = bytes
        let pasteboard = UIPasteboard.general
        pasteboard.setItems([[UTType.png.identifier: bytes]], options: [.localOnly: true])
        let generation = pasteboard.changeCount
        defer {
            input.resignFirstResponder()
            if pasteboard.changeCount == generation { pasteboard.items = [] }
        }
        input.becomeFirstResponder()
        input.paste(nil)
        for _ in 0..<100 {
            if didPaste { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw CocoaError(.fileReadCorruptFile)
    }

    static func verify(_ note: DayNote) throws {
        guard ProcessInfo.processInfo.arguments.contains("--teum-capture") else { throw CocoaError(.fileReadNoPermission) }
        let manager = MediaManager()
        guard didPaste, let expected, let id = note.mediaAttachmentIds?.first,
              manager.mediaAttachments[id]?.noteId == note.id,
              let url = manager.getMediaFilePath(for: id),
              try Data(contentsOf: url) == expected,
              UIImage(contentsOfFile: url.path) != nil else {
            throw CocoaError(.fileReadCorruptFile)
        }

        if note.hasText {
            let pasteboard = UIPasteboard.general
            let count = NoteImagePages.copy(note.text)
            guard count > 0 else { throw CocoaError(.fileWriteUnknown) }
            let generation = pasteboard.changeCount
            defer { if pasteboard.changeCount == generation { pasteboard.items = [] } }
            guard let pages = pasteboard.images, pages.count == count,
                  pages.allSatisfy({ $0.cgImage?.width == 1080 && $0.cgImage?.height == 1350 }) else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
    }
}
#endif
