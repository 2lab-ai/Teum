import CoreGraphics
import Foundation

enum IslandPlacement {
    enum Preference: String { case automatic, left, right }

    static let expanded = CGSize(width: 662, height: 460)

    struct Dock: Equatable {
        let slot: CGRect
        let detached: Bool
        let notchWidth: CGFloat
        let topInset: CGFloat

        init(slot: CGRect, screen: CGRect, notchWidth: CGFloat, topInset: CGFloat) {
            self.slot = slot
            let centered = abs(slot.midX - screen.midX) < 1 && abs(slot.maxY - screen.maxY) < 1
            self.detached = !centered
            self.notchWidth = centered ? notchWidth : 0
            self.topInset = centered ? topInset : 0
        }

        // WebKit retains room for editor controls on a very narrow side.
        // Host messages use logical points, window frames use display points.
        var pageZoom: CGFloat { min(1, slot.width / 280) }
        var compact: CGSize { CGSize(width: 240 + notchWidth, height: max(38, topInset) + 6) }
        var properties: [String: Any] {
            ["platform": "macOS", "notchWidth": notchWidth, "topInset": topInset,
             "maxWidth": max(280, slot.width), "maxHeight": min(expanded.height, floor(slot.height / pageZoom)),
             "detached": detached]
        }

        func frame(_ requested: CGSize) -> CGRect {
            let width = min(ceil(max(requested.width, 120) * pageZoom), slot.width)
            let height = min(ceil(max(requested.height, 32) * pageZoom), slot.height)
            return CGRect(x: (slot.midX - width / 2).rounded(), y: slot.maxY - height, width: width, height: height)
        }
    }

    // Launch order survives PID wrap. Missing or equal timestamps are
    // resolved by the same PID comparison in both processes.
    static func peerFrame(_ frame: CGRect, on screen: CGRect, ownerPID: Int32, currentPID: Int32,
                          ownerLaunch: Date? = nil, currentLaunch: Date? = nil) -> CGRect? {
        guard ownerPID != currentPID, screen.intersects(frame) else { return nil }
        if let ownerLaunch, let currentLaunch, ownerLaunch != currentLaunch {
            guard ownerLaunch < currentLaunch else { return nil }
        } else if ownerPID > currentPID { return nil }
        let width = min(expanded.width, 2 * min(frame.midX - screen.minX, screen.maxX - frame.midX))
        let height = min(expanded.height, frame.maxY - screen.minY)
        return CGRect(x: frame.midX - width / 2, y: frame.maxY - height, width: width, height: height).union(frame)
    }

    static func occupiedFrame(
        _ info: [String: Any],
        on screen: CGRect,
        level: Int,
        currentPID: Int32,
        currentLaunch: Date? = nil,
        peer: (Int32) -> (isPeer: Bool, launch: Date?)
    ) -> CGRect? {
        guard let layer = info[kCGWindowLayer as String] as? Int, abs(layer - level) <= 1,
              let pid = info[kCGWindowOwnerPID as String] as? Int32, pid != currentPID,
              (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
              let raw = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: raw as CFDictionary) else { return nil }
        let frame = CGRect(x: bounds.minX, y: screen.maxY - bounds.maxY,
                           width: bounds.width, height: bounds.height)
        guard frame.width >= 180, frame.height >= 32, frame.intersects(screen) else { return nil }
        if layer == level {
            let owner = peer(pid)
            if owner.isPeer {
                return peerFrame(frame, on: screen, ownerPID: pid, currentPID: currentPID,
                                 ownerLaunch: owner.launch, currentLaunch: currentLaunch)
            }
        }
        guard isEligible(frame, on: screen) else { return nil }
        return normalizedOccupied(frame, on: screen)
    }

    static func candidates(screen: CGRect, size: CGSize, notchWidth: CGFloat, gap: CGFloat,
                           sideTop: CGFloat? = nil) -> [CGRect] {
        guard size.width > 0, size.height > 0, !screen.isEmpty else { return [] }
        let w = min(size.width, screen.width), h = min(size.height, screen.height)
        let step = w + gap
        let offset = (max(w, notchWidth) + w) / 2 + gap
        let sideMaxY = min(screen.maxY, sideTop ?? screen.maxY)
        return [0, offset, -offset, offset + step, -offset - step].enumerated().compactMap { index, dx in
            let maxY = index == 0 ? screen.maxY : sideMaxY
            let height = min(h, maxY - screen.minY)
            guard height > 0 else { return nil }
            let frame = CGRect(x: (screen.midX + dx - w / 2).rounded(), y: maxY - height, width: w, height: height)
            return screen.contains(frame) ? frame : nil
        }
    }

    // Choose the expanded footprint once. Center the compact window within it
    // so the cursor doesn't leave the island when hovering to open.
    static func select(screen: CGRect, size: CGSize, notchWidth: CGFloat, occupied: [CGRect],
                       gap: CGFloat, preference: Preference = .automatic,
                       sideTop: CGFloat? = nil, minimumSide: CGFloat = 200) -> CGRect {
        let slots = candidates(screen: screen, size: size, notchWidth: notchWidth, gap: gap, sideTop: sideTop)
        guard !slots.isEmpty else { return .null }
        let blocks = occupied.filter { screen.intersects($0) }.map { $0.insetBy(dx: -gap, dy: -gap) }
        func free(_ frame: CGRect) -> Bool { !blocks.contains { $0.intersects(frame) } }
        func preferred(_ frame: CGRect) -> Bool {
            switch preference {
            case .automatic: return true
            case .left: return frame.maxX <= screen.midX
            case .right: return frame.minX >= screen.midX
            }
        }
        if let slot = slots.first(where: { preferred($0) && free($0) }) { return slot }

        // Work outward from the notch, including narrow spaces between two
        // occupied windows. Manual placement reserves the center even when
        // the other app's transparent window is absent from the window list.
        let width = min(size.width, screen.width)
        let top = min(screen.maxY, sideTop ?? screen.maxY)
        let height = min(size.height, top - screen.minY)
        guard height > 0 else { return .null }
        let minimum = min(width, 390)
        let reserve = min(screen.width - 2 * (minimum + gap), min(600, screen.width / 2) + 52)
        let center = preference == .automatic ? notchWidth : max(notchWidth, reserve)
        let obstacles = blocks.filter { $0.maxY > top - height && $0.minY < top }
        var narrow: CGRect?
        for sign: CGFloat in preference == .left ? [-1, 1] : [1, -1] {
            var start = center / 2 + gap
            let intervals = obstacles.map { frame -> (CGFloat, CGFloat) in
                let edge = (frame.midX - screen.midX) * sign
                return (edge - frame.width / 2, edge + frame.width / 2)
            }.sorted { $0.0 < $1.0 }
            let edge = screen.width / 2
            for (lo, hi) in intervals + [(edge, edge)] {
                let x0 = screen.midX + start * sign
                let end = screen.midX + min(lo, edge) * sign
                let near = sign > 0 ? ceil(x0) : floor(x0)
                let w = min(width, floor((end - near) * sign))
                if w >= min(minimumSide, width) {
                    let side = CGRect(x: sign > 0 ? near : near - w, y: top - height, width: w, height: height)
                    if w >= minimum { return side }
                    if narrow == nil || (narrow!.width < 280 && w > narrow!.width) { narrow = side }
                }
                start = max(start, hi)
            }
        }

        // Prefer a full-width row to a cramped side. Only scale below 280
        // when neither side can fit the unscaled controls.
        for bottom in blocks.map(\.minY).sorted(by: >) {
            let rowTop = floor(min(top, bottom))
            let h = min(height, rowTop - screen.minY)
            guard h >= min(height, 300) else { continue }
            let row = CGRect(x: (screen.midX - width / 2).rounded(), y: rowTop - h, width: width, height: h)
            if free(row) { return row }
        }
        return narrow ?? slots.first(where: free) ?? .null
    }

    struct Visibility {
        enum Change { case keep, hide, restore }
        private var suspended = false

        mutating func transition(menuOnly: Bool, active: Bool) -> Change {
            let hide = IslandPlacement.shouldHideMenuOnly(menuOnly: menuOnly, active: active)
            guard suspended != hide else { return .keep }
            suspended = hide
            return hide ? .hide : .restore
        }
    }

    static func shouldHideMenuOnly(menuOnly: Bool, active: Bool) -> Bool {
        menuOnly && !active
    }

    // Some islands use a transparent screen-wide host. Reserve the central
    // panel plus its shoulders, not the transparent hit-test area.
    static func normalizedOccupied(_ frame: CGRect, on screen: CGRect) -> CGRect {
        guard frame.width >= screen.width - 2 else { return frame }
        let width = min(screen.width / 2, 600) + 52
        return CGRect(x: screen.midX - width / 2, y: frame.minY, width: width, height: frame.height)
    }

    static func isEligible(_ frame: CGRect, on screen: CGRect) -> Bool {
        guard screen.contains(CGPoint(x: frame.midX, y: screen.midY)),
              abs(frame.maxY - screen.maxY) <= 2 else { return false }
        if frame.width >= screen.width - 2 {
            return abs(frame.minX - screen.minX) <= 2 && (200...800).contains(frame.height)
        }
        return (180...1000).contains(frame.width) && (32...700).contains(frame.height)
    }
}
