import CoreGraphics
import Foundation

@main
struct IslandPlacementTests {
    static func main() {
        let screen = CGRect(x: 0, y: 0, width: 3440, height: 1440)
        let size = CGSize(width: 662, height: 460)
        let candidates = IslandPlacement.candidates(screen: screen, size: size, notchWidth: 120, gap: 20)
        let safeCandidates = IslandPlacement.candidates(screen: screen, size: size, notchWidth: 120, gap: 20, sideTop: 954)
        expect(safeCandidates[0].maxY == 1440 && safeCandidates[1].maxY == 954 && safeCandidates[2].maxY == 954,
               "side slots stay below the visible menu-bar boundary")
        expect(IslandPlacement.shouldHideMenuOnly(menuOnly: true, active: true) == false,
               "active recording/editor stays visible when no slot exists")
        expect(IslandPlacement.shouldHideMenuOnly(menuOnly: true, active: false) == true,
               "idle app may hide when no safe slot exists")
        expect(candidates.count >= 3, "center and side candidates")
        expect(candidates[0] == CGRect(x: 1389, y: 980, width: 662, height: 460), "center is top anchored")
        expect(candidates[1] == CGRect(x: 2071, y: 980, width: 662, height: 460), "right is one island gap away")
        expect(candidates[2] == CGRect(x: 707, y: 980, width: 662, height: 460), "left is one island gap away")

        let center = CGRect(x: 1389, y: 980, width: 662, height: 460)
        let right = IslandPlacement.select(
            screen: screen, size: size, notchWidth: 120, occupied: [center], gap: 20, preference: .automatic
        )
        expect(right == candidates[1], "occupied center selects right")
        expect(!right.insetBy(dx: -20, dy: -20).intersects(center), "selected right clears center gap")

        let left = IslandPlacement.select(
            screen: screen, size: size, notchWidth: 120, occupied: [center, right], gap: 20, preference: .automatic
        )
        expect(left == candidates[2], "occupied center and right selects left")

        let fullWidthIsland = CGRect(x: 0, y: 690, width: 3440, height: 750)
        let normalized = IslandPlacement.normalizedOccupied(fullWidthIsland, on: screen)
        expect(normalized == CGRect(x: 1394, y: 690, width: 652, height: 750),
               "full-width host reserves its centered visible envelope")
        let displaced = IslandPlacement.select(
            screen: screen, size: size, notchWidth: 120, occupied: [normalized], gap: 20, preference: .automatic
        )
        expect(displaced == candidates[1], "full-width host leaves the right slot")

        expect(!IslandPlacement.isEligible(CGRect(x: 0, y: 1314, width: 126, height: 126), on: screen),
               "tiny overlay is excluded")
        expect(IslandPlacement.isEligible(CGRect(x: 1389, y: 980, width: 662, height: 460), on: screen),
               "island-sized window is eligible")

        let preferredLeft = IslandPlacement.select(
            screen: screen, size: size, notchWidth: 120, occupied: [], gap: 20, preference: .left
        )
        expect(preferredLeft == candidates[2], "left preference chooses left")
        let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let overlay = CGRect(x: 430, y: 282, width: 652, height: 700)
        let narrow = IslandPlacement.select(screen: laptop, size: size, notchWidth: 210, occupied: [overlay], gap: 20)
        expect(narrow == CGRect(x: 1102, y: 522, width: 410, height: 460), "adapt right slot width before stacking")
        let narrowLeft = IslandPlacement.select(screen: laptop, size: size, notchWidth: 210, occupied: [overlay],
                                                gap: 20, preference: .left)
        expect(narrowLeft == CGRect(x: 0, y: 522, width: 410, height: 460), "adapt manual left slot")
        let small = CGRect(x: 0, y: 0, width: 1280, height: 800)
        let bar = CGRect(x: 314, y: 580, width: 652, height: 220)
        let row = IslandPlacement.select(screen: small, size: size, notchWidth: 180, occupied: [bar], gap: 20)
        expect(row == CGRect(x: 309, y: 100, width: 662, height: 460), "free row below top zone")
        let tall = CGRect(x: 314, y: 100, width: 652, height: 700)
        let emergency = IslandPlacement.select(screen: small, size: size, notchWidth: 180, occupied: [tall],
                                               gap: 20, sideTop: 775)
        expect(emergency == CGRect(x: 986, y: 315, width: 294, height: 460), "use 294pt emergency side below menu bar")
        let cramped = CGRect(x: 0, y: 0, width: 1024, height: 768)
        let fullHost = IslandPlacement.normalizedOccupied(CGRect(x: 0, y: 18, width: 1024, height: 750), on: cramped)
        expect(fullHost == CGRect(x: 230, y: 18, width: 564, height: 750), "preserve full 750pt vertical reservation")
        let scaled = IslandPlacement.select(screen: cramped, size: size, notchWidth: 180, occupied: [fullHost],
                                            gap: 20, sideTop: 744)
        expect(scaled == CGRect(x: 814, y: 284, width: 210, height: 460), "1024 display uses safe 210pt margin")
        let tiny = IslandPlacement.Dock(slot: scaled, screen: cramped, notchWidth: 180, topInset: 38)
        expect(tiny.pageZoom == 0.75 && tiny.properties["maxWidth"] as? CGFloat == 280 &&
               tiny.properties["maxHeight"] as? CGFloat == 460, "keep 280 logical points in narrow margin")
        expect(tiny.frame(size) == CGRect(x: 814, y: 399, width: 210, height: 345), "scale open dimensions once")
        expect(tiny.frame(CGSize(width: 240, height: 44)) == CGRect(x: 829, y: 711, width: 180, height: 33),
               "same center and top for scaled compact frame")
        let restored = IslandPlacement.select(screen: cramped, size: size, notchWidth: 0, occupied: [], gap: 20)
        let normal = IslandPlacement.Dock(slot: restored, screen: cramped, notchWidth: 0, topInset: 0)
        expect(normal.pageZoom == 1 && normal.frame(size) == CGRect(x: 181, y: 308, width: 662, height: 460),
               "removing blocker restores scale and expanded dimensions")
        let blocked = IslandPlacement.select(screen: cramped, size: size, notchWidth: 180,
                                            occupied: [CGRect(x: 160, y: 18, width: 704, height: 750)], gap: 20)
        expect(blocked.isNull, "no room leaves menu access")
        let shifted = IslandPlacement.select(screen: cramped, size: size, notchWidth: 180,
                                            occupied: [CGRect(x: 240, y: 18, width: 564, height: 750)], gap: 20)
        expect(shifted == CGRect(x: 0, y: 308, width: 220, height: 460), "choose larger of two tiny margins")
        let portrait = CGRect(x: 0, y: 0, width: 1024, height: 1300)
        let upright = IslandPlacement.normalizedOccupied(CGRect(x: 0, y: 550, width: 1024, height: 750), on: portrait)
        let secondRow = IslandPlacement.select(screen: portrait, size: size, notchWidth: 0, occupied: [upright], gap: 20)
        expect(secondRow == CGRect(x: 181, y: 70, width: 662, height: 460), "row below entire host including 20pt gap")
        let visible = CGRect(x: 0, y: 50, width: 1512, height: 932)
        let safe = IslandPlacement.select(screen: visible, size: size, notchWidth: 210, occupied: [overlay],
                                          gap: 20, sideTop: 944)
        expect(safe == CGRect(x: 1102, y: 484, width: 410, height: 460), "menu safe top and nonzero visible origin")
        let short = CGRect(x: 0, y: 40, width: 1512, height: 440)
        let shortSide = IslandPlacement.select(screen: short, size: size, notchWidth: 0,
                                 occupied: [CGRect(x: 430, y: 40, width: 652, height: 440)], gap: 20, sideTop: 450)
        expect(shortSide == CGRect(x: 1102, y: 40, width: 410, height: 410), "short side keeps visible lower bound")
        expect(IslandPlacement.candidates(screen: small, size: CGSize(width: -1, height: 10),
                                          notchWidth: 0, gap: 20).isEmpty, "ignore negative dimensions")
        expect(IslandPlacement.select(screen: small, size: CGSize(width: 240, height: -10), notchWidth: 0,
                                       occupied: [], gap: 20).isNull, "invalid slot cannot be selected")
        expect(!IslandPlacement.isEligible(CGRect(x: 0, y: 1406, width: 3440, height: 34), on: screen),
               "full-width menu bar is not an island")
        expect(!IslandPlacement.isEligible(CGRect(x: 3500, y: 980, width: 662, height: 460), on: screen),
               "window on another display")
        expect(!IslandPlacement.isEligible(CGRect(x: 120, y: 640, width: 500, height: 800), on: screen),
               "unrelated tall window")
        expect(IslandPlacement.isEligible(fullWidthIsland, on: screen), "transparent full-width host")
        expect(!IslandPlacement.isEligible(CGRect(x: 120, y: 700, width: 500, height: 460), on: screen),
               "normal floating window below menu bar")
        let offset = CGRect(x: -1920, y: -100, width: 1920, height: 1080)
        expect(IslandPlacement.select(screen: offset, size: size, notchWidth: 0, occupied: [], gap: 20)
               == CGRect(x: -1291, y: 520, width: 662, height: 460), "no notch and non-zero display origin")
        let dock = IslandPlacement.Dock(slot: narrow, screen: laptop, notchWidth: 210, topInset: 40)
        expect(dock.notchWidth == 0 && dock.topInset == 0 && dock.detached, "side slots are not under a notch")
        expect(dock.frame(size) == narrow, "expanded layout obeys negotiated width")
        let compact = dock.frame(CGSize(width: 240, height: 44))
        expect(compact == CGRect(x: 1187, y: 938, width: 240, height: 44) && narrow.contains(compact),
               "hover target remains inside expanded slot")
        let main = IslandPlacement.Dock(slot: center, screen: screen, notchWidth: 120, topInset: 40)
        expect(main.notchWidth == 120 && main.topInset == 40, "notch contract preserved for center")
        let lower = IslandPlacement.Dock(slot: row, screen: small, notchWidth: 180, topInset: 40)
        expect(lower.notchWidth == 0 && lower.topInset == 0 && lower.detached, "row below does not inherit notch")
        let peer = CGRect(x: 1600, y: 1396, width: 240, height: 44)
        expect(IslandPlacement.peerFrame(peer, on: screen, ownerPID: 2, currentPID: 3) == center,
               "stable reservation for earlier compact peer")
        expect(IslandPlacement.peerFrame(center, on: screen, ownerPID: 3, currentPID: 2) == nil,
               "later peers yield so there is no reciprocal move")
        expect(IslandPlacement.peerFrame(center, on: screen, ownerPID: 3, currentPID: 3) == nil,
               "self excluded")
        let older = Date(timeIntervalSince1970: 100), newer = Date(timeIntervalSince1970: 200)
        expect(IslandPlacement.peerFrame(peer, on: screen, ownerPID: 90000, currentPID: 2,
                                         ownerLaunch: older, currentLaunch: newer) == center,
               "older high PID owns center even after PID wrap")
        expect(IslandPlacement.peerFrame(peer, on: screen, ownerPID: 2, currentPID: 90000,
                                         ownerLaunch: newer, currentLaunch: older) == nil,
               "new low PID yields to older peer")
        expect(IslandPlacement.peerFrame(peer, on: screen, ownerPID: 2, currentPID: 3,
                                         ownerLaunch: older, currentLaunch: older) == center,
               "simultaneous peers use PID tie-break")
        var menu = IslandPlacement.Visibility()
        expect(menu.transition(menuOnly: true, active: false) == .hide, "no room hides idle island")
        expect(menu.transition(menuOnly: false, active: false) == .restore, "A to menu-only to A restores island")
        expect(menu.transition(menuOnly: true, active: true) == .keep, "busy transition does not hide")
        expect(menu.transition(menuOnly: true, active: false) == .hide, "hide on returning to idle")
        expect(menu.transition(menuOnly: false, active: false) == .restore, "recover after busy period")
        let fallback = IslandPlacement.select(screen: small, size: size, notchWidth: 180, occupied: [],
                                              gap: 20, preference: .left)
        expect(fallback.maxX <= 530 && fallback.width >= 280, "manual side remains usable on a small display")
        let constrained = IslandPlacement.select(screen: small, size: size, notchWidth: 180,
                                                 occupied: [tall], gap: 20, preference: .right)
        expect(constrained.width == 294, "manual emergency side is at least 280 points")
        expect(dock.properties["detached"] as? Bool == true && lower.properties["detached"] as? Bool == true &&
               main.properties["detached"] as? Bool == false, "detached rounded-top contract")
        expect(dock.properties["maxWidth"] as? CGFloat == 410 && dock.properties["maxHeight"] as? CGFloat == 460,
               "narrow resize is negotiated with WebKit")
        expect(IslandPlacement.isEligible(CGRect(x: 900, y: 979, width: 600, height: 460), on: screen),
               "allow one point of coordinate rounding")
        func observed(_ layer: Int = 27, owner: Int32 = 1, alpha: Double = 1, peer: Bool = false,
                      bounds: CGRect = CGRect(x: 0, y: 0, width: 3440, height: 750)) -> CGRect? {
            let info: [String: Any] = [kCGWindowLayer as String: NSNumber(value: layer),
                                      kCGWindowOwnerPID as String: NSNumber(value: owner),
                                      kCGWindowAlpha as String: NSNumber(value: alpha),
                                      kCGWindowBounds as String: bounds.dictionaryRepresentation]
            return IslandPlacement.occupiedFrame(info, on: screen, level: 27, currentPID: 3) { _ in (peer, nil) }
        }
        expect(observed() == normalized, "convert CG upper-left coordinates and reserve only visible center")
        expect(observed(25) == nil && observed(0) == nil, "ignore menu bar and regular windows")
        expect(observed(owner: 3) == nil && observed(alpha: 0) == nil, "exclude own and transparent windows")
        expect(observed(28, bounds: CGRect(x: 1390, y: 1, width: 662, height: 460))
               == CGRect(x: 1390, y: 979, width: 662, height: 460), "nearby level and one-point top inset")
        expect(observed(peer: true, bounds: CGRect(x: 1600, y: 0, width: 240, height: 44)) == center,
               "closed Teum peer occupies stable expanded slot")
        print("IslandPlacement tests passed: \(checks) assertions")
    }

    private static var checks = 0
    private static func expect(_ condition: Bool, _ message: String) {
        checks += 1
        guard condition else {
            fputs("FAIL: \(message)\n", stderr)
            exit(1)
        }
    }
}
