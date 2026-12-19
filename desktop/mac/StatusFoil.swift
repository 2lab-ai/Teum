import AppKit
import QuartzCore

// Keep the system template and its hit target intact. Only the masked
// highlight exists during the sweep, with no per-frame work on the main thread.
@MainActor
final class StatusFoil: NSObject {
    private weak var button: NSButton?
    private let reduced: () -> Bool
    private var timer: Timer?
    private weak var overlay: CALayer?
    var enabled = true { didSet { if enabled != oldValue { refresh() } } }

    init(button: NSButton, reduced: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }) {
        self.button = button
        self.reduced = reduced
        super.init()
        button.wantsLayer = true
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refresh),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        for name in [NSApplication.didHideNotification, NSApplication.didUnhideNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        refresh()
    }

    @objc func refresh() {
        timer?.invalidate()
        timer = nil
        overlay?.removeFromSuperlayer()
        guard enabled, !NSApp.isHidden, !reduced() else { return }
        let timer = Timer(fireAt: Date(timeIntervalSinceNow: 1), interval: 15,
                          target: self, selector: #selector(sweep(_:)), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func sweep(_ timer: Timer) {
        guard !reduced(), !NSApp.isHidden else { refresh(); return }
        guard let button, let icon = button.image, let host = button.layer,
              let rect = button.cell?.imageRect(forBounds: button.bounds), !rect.isEmpty else { return }
        let scale = host.contentsScale
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int((rect.width * scale).rounded()),
                pixelsHigh: Int((rect.height * scale).rounded()), bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = rect.size
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        icon.draw(in: CGRect(origin: .zero, size: rect.size), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        guard let image = bitmap.cgImage else { return }

        let clip = CALayer(), mask = CALayer(), band = CAGradientLayer()
        clip.frame = rect
        mask.frame = clip.bounds
        mask.contentsScale = scale
        mask.contents = image
        clip.mask = mask
        band.frame = clip.bounds
        band.startPoint = CGPoint(x: 0.1, y: 0.30)
        band.endPoint = CGPoint(x: 0.9, y: 0.70)
        let dark = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let silver = NSColor(srgbRed: 0.98, green: 0.94, blue: 0.83, alpha: 0.92)
        let blue = NSColor(srgbRed: 0.22, green: 0.76, blue: 0.92, alpha: dark ? 0.86 : 0.65)
        let lilac = NSColor(srgbRed: 0.66, green: 0.46, blue: 0.93, alpha: 0.78)
        band.colors = [blue.withAlphaComponent(0), blue, silver, lilac, lilac.withAlphaComponent(0)].map(\.cgColor)
        band.locations = [0.22, 0.40, 0.50, 0.61, 0.78]
        let motion = CABasicAnimation(keyPath: "transform.translation.x")
        motion.fromValue = -rect.width
        motion.toValue = rect.width
        motion.duration = 1.1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak clip] in clip?.removeFromSuperlayer() }
        band.transform = CATransform3DMakeTranslation(rect.width, 0, 0)
        clip.addSublayer(band)
        host.addSublayer(clip)
        overlay = clip
        band.add(motion, forKey: "foil")
        CATransaction.commit()
    }
}
