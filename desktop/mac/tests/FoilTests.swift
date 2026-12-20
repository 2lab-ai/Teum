import AppKit
import QuartzCore

// Run from the repository root with the canonical SVG. The synthetic
// buttons never enter the status bar or read any Teum data.
@main
@MainActor
struct FoilTests {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let out = CommandLine.arguments.count > 1 ? URL(fileURLWithPath: CommandLine.arguments[1])
            : FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        print("Foil frames", out.path)
        let mark = NSImage(contentsOfFile: "desktop/ui/teum-mark.svg")!
        mark.size = NSSize(width: 18, height: 18)
        mark.isTemplate = true
        var reduced = false
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 56, height: 24),
                             styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        let buttons = [1, 2].map { scale -> NSButton in
            let button = NSButton(frame: NSRect(x: 28 * (scale - 1), y: 0, width: 26, height: 24))
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.image = mark
            button.wantsLayer = true
            button.appearance = NSAppearance(named: scale == 1 ? .aqua : .darkAqua)
            window.contentView!.addSubview(button)
            return button
        }
        window.orderFrontRegardless()
        window.displayIfNeeded()
        let effects = buttons.enumerated().map { i, button -> StatusFoil in
            button.layer!.contentsScale = CGFloat(i + 1)
            return StatusFoil(button: button) { reduced }
        }
        func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        func sample(_ name: String, active: Bool) {
            for (i, button) in buttons.enumerated() {
                let scale = i + 1, width = 18 * scale
                guard button.image === mark && mark.isTemplate else { fail("original template replaced") }
                let foil = button.layer?.sublayers?.first { $0.mask != nil }
                guard (foil != nil) == active else { fail("\(name) expected active=\(active) at \(scale)x") }
                let ctx = CGContext(data: nil, width: width, height: width, bitsPerComponent: 8,
                                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
                var lit = 0, outside = 0
                if let foil {
                    let mask = foil.mask!.contents as! CGImage
                    guard mask.width == width, mask.height == width,
                          let frame = foil.presentation() else { fail("missing live \(scale)x mask or presentation") }
                    // AppKit button layers use top-left coordinates. The
                    // bitmap CGContext starts at the opposite vertical edge.
                    ctx.translateBy(x: 0, y: 18)
                    ctx.scaleBy(x: 1, y: -1)
                    frame.render(in: ctx)
                    let cell = button.cell as! NSButtonCell
                    let rect = cell.imageRect(forBounds: button.bounds)
                    guard rect == foil.frame else { fail("mask and icon frames differ") }
                    let reference = CGContext(data: nil, width: width, height: width, bitsPerComponent: 8,
                                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    reference.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
                    reference.translateBy(x: -rect.minX, y: rect.maxY)
                    reference.scaleBy(x: 1, y: -1)
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(cgContext: reference, flipped: true)
                    cell.drawImage(mark, withFrame: rect, in: button)
                    NSGraphicsContext.restoreGraphicsState()
                    let canonical = CGContext(data: nil, width: width, height: width, bitsPerComponent: 8,
                                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    canonical.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(cgContext: canonical, flipped: false)
                    NSImage(contentsOfFile: "desktop/ui/teum-mark.svg")!.draw(
                        in: CGRect(origin: .zero, size: rect.size), from: .zero, operation: .copy, fraction: 1)
                    NSGraphicsContext.restoreGraphicsState()
                    let actual = ctx.data!.assumingMemoryBound(to: UInt8.self)
                    let cellAlpha = reference.data!.assumingMemoryBound(to: UInt8.self)
                    let markAlpha = canonical.data!.assumingMemoryBound(to: UInt8.self)
                    for (label, image) in [("mask", canonical.makeImage()!), ("cell", reference.makeImage()!)] {
                        let bitmap = NSBitmapImageRep(cgImage: image)
                        try! bitmap.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("\(label)-\(scale)x.png"))
                    }
                    for n in stride(from: 3, to: width * width * 4, by: 4) {
                        // AppKit adapts the template tint. Check the exact raw SVG
                        // alpha as well as the footprint of the drawn button cell.
                        if Int(actual[n]) > Int(markAlpha[n]) + 1 || (cellAlpha[n] == 0 && actual[n] > 1) {
                            print("mismatch", n/4, actual[n], markAlpha[n], cellAlpha[n])
                            outside += 1
                        }
                        if actual[n] > 0 { lit += 1 }
                    }
                    guard lit > 0 else { fail("empty sweep") }
                }
                let bitmap = NSBitmapImageRep(cgImage: ctx.makeImage()!)
                try! bitmap.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("\(name)-\(scale)x.png"))
                print("\(name) \(scale)x lit=\(lit) outside=\(outside)")
                guard outside == 0 else { fail("foil outside NSButtonCell image") }
            }
        }
        wait(0.35)
        sample("idle", active: false)
        wait(1.00)
        sample("early", active: true)
        wait(0.20)
        sample("sweep", active: true)
        wait(0.20)
        sample("late", active: true)
        wait(0.68)
        sample("restored", active: false)
        wait(12.0)
        sample("interval", active: false)
        wait(2.12)
        sample("repeat", active: true)
        reduced = true
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        wait(1.55)
        sample("reduced", active: false)
        reduced = false
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        wait(1.55)
        sample("resumed", active: true)
        reduced = true
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        sample("cancelled", active: false)
        reduced = false
        effects.forEach { $0.enabled = false }
        wait(1.55)
        sample("hidden", active: false)
        window.close()
        print("PASS: 1x and 2x status foil, 15s repeat, restore, reduce motion and cancellation")
    }

    private static func fail(_ message: String) -> Never {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}
