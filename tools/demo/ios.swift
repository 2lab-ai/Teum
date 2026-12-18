// Compiled only into the simulator capture by ios-direct.py. The renderer,
// editor, save operation and persistence are the same as in the shipped app.
#if TEUM_CAPTURE && targetEnvironment(simulator)
import SwiftUI
import UIKit
import TeumCore
import TeumApple

@MainActor
enum CaptureDemo {
    static let compose = Notification.Name("TeumDemoCompose")
    static let calendar = Notification.Name("TeumDemoCalendar")
    static let showGitHub = Notification.Name("TeumDemoShowGitHub")
    static var openedGitHub = false

    // The only image provided to the app is a disposable clipboard fixture.
    private static func rideCard() -> UIImage {
        let size = CGSize(width: 760, height: 480)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let ctx = renderer.cgContext
            ctx.setFillColor(UIColor(white: 0.10, alpha: 1).cgColor)
            ctx.fill(CGRect(origin: .zero, size: size))
            let heading: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 23, weight: .medium),
                .foregroundColor: UIColor(white: 0.85, alpha: 1)]
            ("HANGANG   /   SUNSET RIDE" as NSString).draw(at: CGPoint(x: 48, y: 44), withAttributes: heading)
            ("18.6 km" as NSString).draw(at: CGPoint(x: 46, y: 94), withAttributes: [
                .font: UIFont.systemFont(ofSize: 92, weight: .bold), .foregroundColor: UIColor.white])
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fillEllipse(in: CGRect(x: 530, y: 116, width: 142, height: 142))
            for row in 0..<14 {
                ctx.beginPath()
                for x in stride(from: 0, through: 760, by: 4) {
                    let y = 268.0 + Double(row) * 18 + sin(Double(x) * 0.012 + Double(row) * 0.25) * 24.0
                    let point = CGPoint(x: CGFloat(x), y: CGFloat(y))
                    if x == 0 { ctx.move(to: point) } else { ctx.addLine(to: point) }
                }
                ctx.setLineWidth(3)
                ctx.setStrokeColor(UIColor(white: 0.94 - CGFloat(row) * 0.045, alpha: 1).cgColor)
                ctx.strokePath()
            }
        }
    }
    private static var running = false

    // Read only this simulator app's own window. Waiting for each frame before
    // advancing keeps the same storyboard on CPU-limited headless runners.
    private static var frameIndex = 0
    private static let storeShots = ProcessInfo.processInfo.arguments.contains("--store-shots")

    private static func snapshot() -> Data? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
        guard let window = windows.first(where: { $0.isKeyWindow && $0.windowLevel == .normal })
                ?? windows.first(where: { !$0.isHidden && $0.windowLevel == .normal }),
              !window.bounds.isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = storeShots ? window.traitCollection.displayScale : 2
        format.opaque = true
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        for useLayer in [false, true] {
            let image = renderer.image { context in
                if useLayer {
                    window.layer.render(in: context.cgContext)
                } else {
                    window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                }
            }
            // A failed compositor readback can succeed but return a solid image.
            var pixels = [UInt8](repeating: 0, count: 128 * 256)
            guard let cg = image.cgImage else { continue }
            let visible = pixels.withUnsafeMutableBytes { bytes -> Bool in
                guard let ctx = CGContext(data: bytes.baseAddress, width: 128, height: 256,
                                          bitsPerComponent: 8, bytesPerRow: 128,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
                else { return false }
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 128, height: 256))
                let minPixel = Int(bytes.min() ?? 0)
                let maxPixel = Int(bytes.max() ?? 0)
                return maxPixel - minPixel > 40
            }
            if visible { return image.pngData() }
        }
        return nil
    }

    private static func frames(_ count: Int) async throws {
        for _ in 0..<count {
            try await Task.sleep(for: .milliseconds(125))
            if storeShots && ![26, 72, 89, 133, 148].contains(frameIndex) {
                frameIndex += 1
                continue
            }
            var png: Data?
            for _ in 0..<6 {
                png = autoreleasepool { snapshot() }
                if png != nil { break }
                try await Task.sleep(for: .milliseconds(200))
            }
            guard let png else { throw CocoaError(.fileReadCorruptFile) }
            let name = String(format: "frame-%04d.png", frameIndex)
            try png.write(to: URL.documentsDirectory.appendingPathComponent(name),
                          options: .withoutOverwriting)
            frameIndex += 1
        }
    }

    static func play(tab: Binding<Int>, notes: DayNoteManager, dates: DDayManager) async {
        guard !running, ProcessInfo.processInfo.arguments.contains("--teum-capture"),
              notes.loadAllNotes(includeDeleted: true).isEmpty, dates.ddays.isEmpty else { return }
        running = true
        let folder = URL.documentsDirectory
        let day = Calendar.current
        let now = Date()
        let prompts = [
            "퇴근길에 한 정거장 먼저 내려 걸었다.",
            "산책 중에 떠오른 아이디어를 한 줄로 남겼다.",
            "비 그친 오후, 창가에서 책을 읽었다.",
            "이번 주말에는 자전거를 타고 강을 따라가자."
        ]
        let samples = (1...100).filter { $0 < 5 || ($0 * 13) % 19 < 8 }.map { offset in
            DayNote(date: day.date(byAdding: .day, value: -offset, to: now)!,
                    text: prompts[(offset - 1) % prompts.count])
        }
        notes.saveNotes(samples, suppressSyncQueue: true)
        dates.add(DDay(title: "한강 자전거 여행", date: day.date(byAdding: .day, value: 7, to: now)!))
        guard notes.loadAllNotes().count == samples.count, dates.ddays.count == 1 else { return }
        do {
            try Data("ready".utf8).write(to: folder.appendingPathComponent("ready"), options: .atomic)
            while !FileManager.default.fileExists(atPath: folder.appendingPathComponent("recording").path) {
                try await Task.sleep(for: .milliseconds(100))
            }
            try await frames(13)
            withAnimation { tab.wrappedValue = 1 }
            try await frames(15)
            withAnimation { tab.wrappedValue = 2 }
            try await frames(10)
            try await NotePasteProbe.paste(rideCard())
            try await frames(13)
            let sentence = "강을 따라 달리다 노을을 만났다."
            let center = NotificationCenter.default
            for index in sentence.indices {
                center.post(name: compose, object: String(sentence[...index]))
                try await frames(1)
            }
            try await frames(5)
            center.post(name: compose, object: nil)
            try await frames(16)
            if storeShots { try await Task.sleep(for: .seconds(1)) }
            NotePasteProbe.stage = "verify first note and text"
            let persisted = notes.loadAllNotes()
            guard persisted.count == samples.count + 1,
                  persisted.filter({ $0.text == sentence }).count == 1 else { throw CocoaError(.fileReadCorruptFile) }
            guard let saved = persisted.first(where: { $0.text == sentence }) else { throw CocoaError(.fileReadCorruptFile) }
            try NotePasteProbe.verify(saved)
            try await frames(4)
            try await NotePasteProbe.paste()
            try await frames(10)
            center.post(name: compose, object: nil)
            try await frames(13)
            if storeShots { try await Task.sleep(for: .seconds(1)) }
            NotePasteProbe.stage = "verify photo-only note"
            let updated = notes.loadAllNotes()
            guard updated.count == samples.count + 2,
                  let photo = updated.first(where: { !$0.hasText && $0.mediaAttachmentIds?.count == 1 })
            else { throw CocoaError(.fileReadCorruptFile) }
            try NotePasteProbe.verify(photo)
            NotePasteProbe.stage = "open calendar and GitHub"
            center.post(name: calendar, object: nil)
            try await frames(18)
            withAnimation { tab.wrappedValue = 0 }
            try await frames(15)
            withAnimation { tab.wrappedValue = 3 }
            try await frames(12)
            center.post(name: showGitHub, object: nil)
            try await frames(24)
            guard openedGitHub else { throw CocoaError(.fileNoSuchFile) }
            try Data("saved".utf8).write(to: folder.appendingPathComponent("done"), options: .atomic)
        } catch {
            try? Data(("failed at " + NotePasteProbe.stage).utf8).write(to: folder.appendingPathComponent("done"), options: .atomic)
            print("Capture interrupted: \(error.localizedDescription)")
        }
    }
}
#endif
