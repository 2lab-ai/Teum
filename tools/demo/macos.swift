import AppKit
import WebKit

/// Compiled only into the temporary capture executable. WebKit snapshots exclude
/// desktop content, system notifications and unrelated windows.
@MainActor
final class DesktopCapture {
    let view: WKWebView
    let folder: URL
    var frame = 0
    var waits = 0

    private init(_ view: WKWebView, folder: URL) {
        self.view = view
        self.folder = folder
    }

    static func start(_ view: WKWebView) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["TEUM_FRAMES"], let driver = env["TEUM_DRIVER"],
              let script = try? String(contentsOfFile: driver, encoding: .utf8) else { exit(1) }
        let capture = DesktopCapture(view, folder: URL(fileURLWithPath: dir))
        view.evaluateJavaScript(script) { value, error in
            guard value as? String == "ready" else { capture.fail(error) }
            capture.next()
        }
    }

    func fail(_ error: Error?) -> Never {
        print("macOS capture stopped at frame \(frame): \(String(describing: error))")
        exit(1)
    }

    func next() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) { [self] in
            view.evaluateJavaScript("window.recordTeumStep()") { [self] value, error in
                switch value as? String {
                case "done": NSApp.terminate(nil)
                case "wait":
                    waits += 1
                    if waits > 120 { fail(nil) }
                    next()
                case "capture":
                    waits = 0
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) { [self] in
                        view.takeSnapshot(with: nil) { [self] shot, error in
                            guard let shot else { fail(error) }
                            do { try save(shot) } catch { fail(error) }
                            frame += 1
                            next()
                        }
                    }
                default: fail(error)
                }
            }
        }
    }

    // Inspect the native view before compositing. A CSS-only capture misses
    // WebKit's opaque backing, while the silhouette's soft shadow is expected.
    static func hasTransparentMargins(_ shot: NSImage) -> Bool {
        guard let tiff = shot.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return false }
        let w = bitmap.pixelsWide, h = bitmap.pixelsHigh
        let dx = max(1, Int(2 * CGFloat(w) / shot.size.width))
        let dy = max(1, Int(2 * CGFloat(h) / shot.size.height))
        let samples = [(dx, h/2), (w-1-dx, h/2), (dx, h-dy), (w/2, h-dy), (w-1-dx, h-dy)]
        return samples.allSatisfy { (bitmap.colorAt(x: $0.0, y: $0.1)?.alphaComponent ?? 1) < 0.25 }
            && (bitmap.colorAt(x: w/2, y: dy)?.alphaComponent ?? 0) > 0.95
    }

    func save(_ shot: NSImage) throws {
        // Stable compact and expanded frames in desktop.js, outside dialogs.
        if (frame == 2 || frame == 16) && !Self.hasTransparentMargins(shot) {
            print("Expected transparent island margins and an opaque interior at frame \(frame)")
            fail(nil)
        }
        let canvas = NSSize(width: 768, height: 512)
        let image = NSImage(size: canvas)
        image.lockFocus()
        NSColor(srgbRed: 0.90, green: 0.925, blue: 0.95, alpha: 1).setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: canvas)).fill()
        shot.draw(at: NSPoint(x: (canvas.width - shot.size.width) / 2,
                              y: canvas.height - shot.size.height),
                  from: .zero, operation: .sourceOver, fraction: 1)
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { fail(nil) }
        try png.write(to: folder.appendingPathComponent(String(format: "%04d.png", frame)))
    }
}
