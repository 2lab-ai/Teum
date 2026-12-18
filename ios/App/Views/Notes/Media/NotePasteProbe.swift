#if TEUM_CAPTURE && targetEnvironment(simulator) && !EXTENSION
import TeumApple
import TeumCore
import UIKit
import UniformTypeIdentifiers

/// Runs only in the disposable demo simulator. Exercise the same responder
/// and draft as the keyboard paste action, then reload from the disk index.
@MainActor
enum NotePasteProbe {
    static var stage = "before paste"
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

    static func paste(_ image: UIImage? = nil) async throws {
        guard ProcessInfo.processInfo.arguments.contains("--teum-capture") else { throw CocoaError(.fileReadCorruptFile) }
        stage = "locate note field"
        var input: NoteTextField?
        for _ in 0..<100 {
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                for window in scene.windows where !window.isHidden && window.windowLevel == .normal {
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
        let pasteboard = UIPasteboard.general
        if let image {
            guard let bytes = image.pngData() else { throw CocoaError(.fileReadCorruptFile) }
            pasteboard.setItems([[UTType.png.identifier: bytes]], options: [.localOnly: true])
        }
        // The second call pastes the card copied by the app itself.
        for _ in 0..<40 {
            if pasteboard.hasImages && pasteboard.data(forPasteboardType: UTType.png.identifier) != nil { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        stage = "read source PNG"
        guard let source = pasteboard.data(forPasteboardType: UTType.png.identifier),
              let received = UIImage(data: source),
              received.cgImage?.width == (image?.cgImage?.width ?? 1080),
              received.cgImage?.height == (image?.cgImage?.height ?? 1350) else { throw CocoaError(.fileReadCorruptFile) }
        expected = source
        stage = "UIKit paste"
        let generation = pasteboard.changeCount
        defer {
            input.resignFirstResponder()
            if pasteboard.changeCount == generation { pasteboard.items = [] }
        }
        input.becomeFirstResponder()
        input.paste(nil)
        for _ in 0..<100 {
            if didPaste { stage = "waiting for saved note"; return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw CocoaError(.fileReadCorruptFile)
    }

    static func verify(_ note: DayNote) throws {
        guard ProcessInfo.processInfo.arguments.contains("--teum-capture") else { throw CocoaError(.fileReadNoPermission) }
        let manager = MediaManager()
        stage = "saved attachment ID"
        guard didPaste, let expected, let id = note.mediaAttachmentIds?.first else { throw CocoaError(.fileReadCorruptFile) }
        stage = "saved attachment owner"
        guard manager.mediaAttachments[id]?.noteId == note.id else { throw CocoaError(.fileReadCorruptFile) }
        stage = "original path"
        guard let url = manager.getMediaFilePath(for: id) else { throw CocoaError(.fileNoSuchFile) }
        stage = "original PNG bytes"
        guard try Data(contentsOf: url) == expected, UIImage(contentsOfFile: url.path) != nil else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if note.hasText {
            stage = "render note card"
            let pasteboard = UIPasteboard.general
            let count = NoteImagePages.copy(note.text)
            guard count > 0 else { throw CocoaError(.fileWriteUnknown) }
            stage = "read note card"
            guard pasteboard.numberOfItems == count else { throw CocoaError(.fileReadCorruptFile) }
            for item in pasteboard.items {
                guard let page = item[UTType.png.identifier] as? Data ?? pasteboard.data(forPasteboardType: UTType.png.identifier)
                else { throw CocoaError(.fileReadCorruptFile) }
                stage = "verify note card dimensions"
                guard let image = UIImage(data: page)?.cgImage, image.width == 1080, image.height == 1350 else {
                    throw CocoaError(.fileReadCorruptFile)
                }
            }
        }
        stage = "image verified"
    }
}
#endif
