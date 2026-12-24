import AppKit
import CoreGraphics
import WebKit
import UniformTypeIdentifiers

private final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // AppKit would otherwise push the island below the menu bar on resize.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown && !isKeyWindow { makeKey() }
        super.sendEvent(event)
    }
}

private final class IslandWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // An accessory app doesn't own a conventional Edit menu.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command || flags == [.command, .shift] {
            let selector: Selector?
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": selector = #selector(NSText.selectAll(_:))
            case "c": selector = #selector(NSText.copy(_:))
            case "v": selector = #selector(NSText.paste(_:))
            case "x": selector = #selector(NSText.cut(_:))
            case "z": selector = flags.contains(.shift) ? Selector(("redo:")) : Selector(("undo:"))
            case "q": NSApp.terminate(nil); return true
            default: selector = nil
            }
            if let selector, NSApp.sendAction(selector, to: nil, from: self) { return true }
        }
        return super.performKeyEquivalent(with: event)
    }
}

private struct ScreenLayout: Equatable {
    static let level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
    let dock: IslandPlacement.Dock
    let menuOnly: Bool

    init(screen: NSScreen, preference: IslandPlacement.Preference) {
        var bounds = screen.frame
        bounds.origin.y = screen.visibleFrame.minY
        bounds.size.height = screen.frame.maxY - bounds.minY
        var notch: CGFloat = 0
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notch = max(0, right.minX - left.maxX)
        }
        let occupied = Self.occupied(on: screen.frame)
        let sideTop = min(screen.visibleFrame.maxY, screen.frame.maxY - screen.safeAreaInsets.top)
        var slot = IslandPlacement.select(screen: bounds, size: IslandPlacement.expanded, notchWidth: notch,
                                          occupied: occupied, gap: 20, preference: preference, sideTop: sideTop)
        menuOnly = slot.isNull
        if menuOnly {
            // Keep active controls in a detached margin even when no normal
            // workspace fits. The idle island waits in the status menu.
            slot = IslandPlacement.select(screen: bounds, size: IslandPlacement.expanded, notchWidth: notch,
                                          occupied: occupied, gap: 20, preference: preference,
                                          sideTop: sideTop, minimumSide: 120)
            if slot.isNull {
                slot = CGRect(x: screen.visibleFrame.minX, y: screen.visibleFrame.minY,
                              width: min(240, screen.frame.width / 5), height: min(460, screen.visibleFrame.height))
            }
        }
        dock = IslandPlacement.Dock(slot: slot, screen: screen.frame, notchWidth: notch, topInset: screen.safeAreaInsets.top)
    }

    private static func occupied(on screen: CGRect) -> [CGRect] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else { return [] }
        let ownLaunch = NSRunningApplication.current.launchDate
        return windows.compactMap { info in
            IslandPlacement.occupiedFrame(info, on: screen, level: level.rawValue,
                                          currentPID: ownPID, currentLaunch: ownLaunch) { pid in
                guard let id = Bundle.main.bundleIdentifier,
                      let app = NSRunningApplication(processIdentifier: pid), app.bundleIdentifier == id else {
                    return (false, nil)
                }
                return (true, app.launchDate)
            }
        }
    }
}

@main
@MainActor
final class Teum: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    private let page = Bundle.main.resourceURL!.appendingPathComponent("ui/index.html").standardizedFileURL
    private var web: IslandWebView!
    private var panel: IslandPanel!
    private var status: NSStatusItem!
    private var statusFoil: StatusFoil?
    private var audio: Audio!
    private var engine: Engine!
    private var chooser: NSOpenPanel?
    private var calendarDialog: NSSavePanel?
    private var layout: ScreenLayout!
    private var hiddenByUser = false
    private var panelExpanded = false
    private var placementVisibility = IslandPlacement.Visibility()
    private var spaceNotice: NSMenuItem?
    private var placementTimer: Timer?
    private let placementPreferenceKey = "teum.islandPlacement"

    static func main() {
        signal(SIGPIPE, SIG_IGN)
        let delegate = Teum()
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let fm = FileManager.default
        let binary = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("teum-engine")
        var home = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Teum")
        #if !TEUM_MAC_STORE
        if let data = ProcessInfo.processInfo.environment["TEUM_HOME"], data.hasPrefix("/") {
            home = URL(fileURLWithPath: data)
        }
        #endif
        do {
            guard fm.isReadableFile(atPath: page.path), fm.isExecutableFile(atPath: binary.path) else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            audio = try Audio(home: home)
            engine = Engine(executable: binary, home: home)
            try presentPage()
            installMenu()
        } catch {
            let alert = NSAlert()
            alert.messageText = "Teum을 시작할 수 없어요."
            alert.informativeText = error.localizedDescription
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    private func presentPage() throws {
        guard let screen = NSScreen.screens.first else { throw CocoaError(.featureUnsupported) }
        layout = ScreenLayout(screen: screen, preference: placementPreference)
        let rect = layout.dock.frame(layout.dock.compact)
        panel = IslandPanel(contentRect: rect, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.title = "Teum"
        panel.isFloatingPanel = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.level = ScreenLayout.level

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let bootstrap = try JSONSerialization.data(withJSONObject: layout.dock.properties)
        let source = "window.teumHost = " + String(decoding: bootstrap, as: UTF8.self)
        config.userContentController.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.add(self, name: "teum")
        web = IslandWebView(frame: NSRect(origin: .zero, size: rect.size), configuration: config)
        web.setValue(false, forKey: "drawsBackground")
        web.pageZoom = layout.dock.pageZoom
        web.underPageBackgroundColor = .clear
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = false
        web.allowsMagnification = false
        panel.contentView = web
        web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    func webView(_ view: WKWebView, decidePolicyFor navigation: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let allowed = navigation.targetFrame?.isMainFrame == true &&
            navigation.request.url?.standardizedFileURL == page && navigation.navigationType == .other
        decisionHandler(allowed ? .allow : .cancel)
    }

    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
        refreshPlacement()
        // The page can already have opened the panel to say something.
        if !hiddenByUser && (!layout.menuOnly || isBusy) { panel.orderFrontRegardless() }
        if !hiddenByUser { watchPlacement() }
        #if TEUM_DEMO
        DesktopCapture.start(view)
        #endif
    }

    func webView(_ view: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        guard frame.isMainFrame, view.url?.standardizedFileURL == page, chooser == nil else {
            completionHandler(nil)
            return
        }
        let dialog = NSOpenPanel()
        chooser = dialog
        dialog.canChooseDirectories = false
        dialog.canChooseFiles = true
        dialog.allowsMultipleSelection = false
        dialog.begin { [weak self] response in
            self?.chooser = nil
            self?.panel.makeKeyAndOrderFront(nil)
            completionHandler(response == .OK ? dialog.urls : nil)
        }
        dialog.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
        dialog.makeKeyAndOrderFront(nil)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.webView === web, web.url?.standardizedFileURL == page,
              let raw = message.body as? String, let data = raw.data(using: .utf8),
              let request = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let id = request["id"] as? Int, let op = request["op"] as? String else { return }
        let action = request["action"] as? String ?? ""
        let send: ([String: Any]) -> Void = { [weak self] value in
            guard let bytes = try? JSONSerialization.data(withJSONObject: value) else { return }
            self?.reply(id, json: String(decoding: bytes, as: UTF8.self))
        }
        #if TEUM_DEMO
        let clipboard = NSPasteboard(name: .init("ai.twolab.teum.demo.\(ProcessInfo.processInfo.processIdentifier)"))
        #else
        let clipboard = NSPasteboard.general
        #endif
        switch op {
        case "window":
            switch action {
            case "resize":
                guard let w = request["width"] as? Double, let h = request["height"] as? Double else {
                    return send(["ok": false, "error": "잘못된 창 크기예요."])
                }
                panelExpanded = h > 100
                panel.setFrame(layout.dock.frame(NSSize(width: w, height: h)), display: true)
                if layout.menuOnly && !hiddenByUser { updatePlacementVisibility() }
            case "show": revealPanel()
            case "hide": hidePanel()
            case "quit": NSApp.terminate(nil)
            default: return send(["ok": false, "error": "창 요청을 처리할 수 없어요."])
            }
            send(["ok": true])
        case "pasteImage":
            guard let image = NSImage(pasteboard: clipboard),
                  let tiff = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let png = bitmap.representation(using: .png, properties: [:]),
                  png.count <= 32_000_000 else {
                return send(["error": "클립보드에 붙여넣을 수 있는 이미지가 없어요."])
            }
            send(["image": "data:image/png;base64," + png.base64EncodedString()])
        case "external":
            let destinations = [
                "signup": "https://github.com/signup",
                "token": "https://github.com/settings/tokens/new?scopes=repo&description=Teum%20Backup",
                "tokenExisting": "https://github.com/settings/personal-access-tokens/new?contents=write&name=Teum%20Sync"
            ]
            // GitHub can refuse a second token with the same name. Both links end with the name,
            // so add the time and a renewal or another device works without editing it.
            let stamp = DateFormatter()
            stamp.locale = Locale(identifier: "en_US_POSIX")
            stamp.dateFormat = "'%20'yyyy-MM-dd'%20'HHmm"
            let suffix = action == "signup" ? "" : stamp.string(from: Date())
            guard let target = destinations[action], let url = URL(string: target + suffix), NSWorkspace.shared.open(url) else {
                return send(["error": "GitHub를 열지 못했어요. 기본 브라우저를 확인하세요."])
            }
            send(["ok": true])
        case "copyImage":
            guard let encoded = request["png"] as? String, encoded.utf8.count <= 16_000_000,
                  let png = Data(base64Encoded: encoded), let image = NSImage(data: png),
                  image.size.width > 0, image.size.height > 0 else {
                return send(["error": "이미지를 만들 수 없어요."])
            }
            let item = NSPasteboardItem()
            item.setData(png, forType: .png)
            if let tiff = image.tiffRepresentation { item.setData(tiff, forType: .tiff) }
            clipboard.clearContents()
            guard clipboard.writeObjects([item]) else { return send(["error": "이미지를 복사하지 못했어요."]) }
            send(["ok": true])
        case "calendar":
            guard calendarDialog == nil, let contents = request["ics"] as? String,
                  contents.hasPrefix("BEGIN:VCALENDAR\r\n"), contents.utf8.count <= 4_000_000 else {
                return send(["error": "일정 파일을 만들 수 없어요."])
            }
            let dialog = NSSavePanel()
            calendarDialog = dialog
            dialog.nameFieldStringValue = "Teum.ics"
            dialog.allowedContentTypes = [UTType(filenameExtension: "ics") ?? .data]
            dialog.prompt = "저장하고 열기"
            dialog.begin { [weak self] response in
                self?.calendarDialog = nil
                guard response == .OK, let url = dialog.url else {
                    return send(["cancelled": true])
                }
                do {
                    try Data(contents.utf8).write(to: url, options: .atomic)
                    send(["ok": true, "opened": NSWorkspace.shared.open(url)])
                } catch { send(["error": "일정 파일을 저장하지 못했어요."]) }
            }
            dialog.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
            dialog.makeKeyAndOrderFront(nil)
        case "record":
            if action == "settings" {
                // Only an explicit user action can open one of these local panes.
                let panes = [
                    "input": "com.apple.Sound-Settings.extension?input",
                    "mic": "com.apple.preference.security?Privacy_Microphone",
                    "speech": "com.apple.preference.security?Privacy_SpeechRecognition"
                ]
                guard let name = request["name"] as? String, let pane = panes[name],
                      let url = URL(string: "x-apple.systempreferences:" + pane), NSWorkspace.shared.open(url) else {
                    return send(["error": "시스템 설정에서 마이크와 음성 인식을 확인하세요."])
                }
                return send(["ok": true])
            }
            if ["start", "transcribe"].contains(action), audio.needsPermissionWindow {
                // Permission dialogs are otherwise easy to miss because Teum is an accessory app.
                NSApp.activate(ignoringOtherApps: true)
                panel.makeKeyAndOrderFront(nil)
            }
            audio.handle(action: action, name: request["name"] as? String, complete: send)
        case "captureStatus":
            audio.status(name: request["name"] as? String, complete: send)
        default:
            engine.call(data) { [weak self] json in self?.reply(id, json: json) }
        }
    }

    private func reply(_ id: Int, json: String) {
        // Arguments cross WebKit as structured data, including quotes and arbitrary note text.
        web.callAsyncJavaScript("window.teumReply(id, JSON.parse(json))",
                                 arguments: ["id": id, "json": json], in: nil, in: .page, completionHandler: nil)
    }

    private func installMenu() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let mark = page.deletingLastPathComponent().appendingPathComponent("teum-mark.svg")
        if let icon = NSImage(contentsOf: mark) {
            icon.size = NSSize(width: 18, height: 18)
            icon.isTemplate = true
            icon.accessibilityDescription = "Teum"
            if let button = status.button {
                button.image = icon
                statusFoil = StatusFoil(button: button)
            }
        } else {
            status.button?.image = NSImage(systemSymbolName: "square.and.pencil", accessibilityDescription: "Teum")
        }
        status.button?.setAccessibilityLabel("Teum")
        status.button?.toolTip = "Teum"
        let menu = NSMenu()
        spaceNotice = menu.addItem(withTitle: "아일랜드를 놓을 공간이 부족합니다", action: nil, keyEquivalent: "")
        spaceNotice?.isEnabled = false
        spaceNotice?.isHidden = !layout.menuOnly
        for (title, action) in [("Teum 열기", "open"), ("새 노트", "new"), ("음성 메모", "voice"),
                                ("검색", "search"), ("접기", "close"), ("숨기기", "hide")] {
            let item = menu.addItem(withTitle: title, action: #selector(command(_:)), keyEquivalent: "")
            item.representedObject = action
            item.target = self
        }
        menu.addItem(.separator())
        let positions = NSMenu()
        let position = menu.addItem(withTitle: "아일랜드 위치", action: nil, keyEquivalent: "")
        position.submenu = positions
        for (title, value) in [("자동", IslandPlacement.Preference.automatic), ("왼쪽", .left), ("오른쪽", .right)] {
            let item = positions.addItem(withTitle: title, action: #selector(setPlacement(_:)), keyEquivalent: "")
            item.representedObject = value.rawValue
            item.state = value == placementPreference ? .on : .off
            item.target = self
        }
        menu.addItem(.separator())
        for (title, page) in [("개인정보 처리방침", "PRIVACY"), ("도움말 및 지원", "SUPPORT")] {
            let item = menu.addItem(withTitle: title, action: #selector(openHelp(_:)), keyEquivalent: "")
            item.representedObject = page
            item.target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Teum 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = menu
    }

    private var placementPreference: IslandPlacement.Preference {
        IslandPlacement.Preference(rawValue: UserDefaults.standard.string(forKey: placementPreferenceKey) ?? "") ?? .automatic
    }

    @objc private func setPlacement(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String else { return }
        UserDefaults.standard.set(value, forKey: placementPreferenceKey)
        for item in sender.menu?.items ?? [] { item.state = item === sender ? .on : .off }
        refreshPlacement()
    }

    @objc private func openHelp(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, ["PRIVACY", "SUPPORT"].contains(name),
              let url = URL(string: "https://github.com/2lab-ai/Teum/blob/main/store/site/\(name).md") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func command(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? String else { return }
        if action == "hide" { hidePanel() } else { show(action) }
    }

    private func show(_ action: String) {
        if action == "close" && layout.menuOnly && !panel.isVisible { return }
        revealPanel()
        panel.makeFirstResponder(web)
        web.callAsyncJavaScript("window.teumShow(action)", arguments: ["action": action],
                                 in: nil, in: .page, completionHandler: nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if panel != nil { show("open") }
        return true
    }

    private func hidePanel() {
        hiddenByUser = true
        statusFoil?.enabled = false
        placementTimer?.invalidate()
        placementTimer = nil
        panel.orderOut(nil)
    }

    private func revealPanel() {
        hiddenByUser = false
        statusFoil?.enabled = true
        refreshPlacement()
        watchPlacement()
        panel.makeKeyAndOrderFront(nil)
    }

    private var isBusy: Bool {
        panelExpanded || audio?.busy == true || chooser != nil || calendarDialog != nil
    }

    private func watchPlacement() {
        guard placementTimer == nil else { return }
        // Nonparticipating panels can resize or disappear without launching
        // or terminating an app. Poll only window metadata while active.
        placementTimer = Timer.scheduledTimer(timeInterval: 0.8, target: self,
                                              selector: #selector(refreshPlacement(_:)), userInfo: nil, repeats: true)
        placementTimer?.tolerance = 0.15
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        refreshPlacement()
    }

    @objc private func refreshPlacement(_ timer: Timer? = nil) {
        guard let panel, let web, !hiddenByUser, let screen = NSScreen.screens.first else { return }
        let next = ScreenLayout(screen: screen, preference: placementPreference)
        let previous = layout!
        layout = next
        if previous != next {
            let requested = panelExpanded ? IslandPlacement.expanded : next.dock.compact
            web.pageZoom = next.dock.pageZoom
            panel.setFrame(next.dock.frame(requested), display: true)
            if previous.dock.properties as NSDictionary != next.dock.properties as NSDictionary {
                web.callAsyncJavaScript("window.teumHost = info; window.dispatchEvent(new Event('teumHostChanged'))",
                                         arguments: ["info": next.dock.properties], in: nil, in: .page, completionHandler: nil)
            }
        }
        updatePlacementVisibility()
    }

    private func updatePlacementVisibility() {
        spaceNotice?.isHidden = !layout.menuOnly
        switch placementVisibility.transition(menuOnly: layout.menuOnly, active: isBusy) {
        case .hide: panel.orderOut(nil)
        case .restore: panel.orderFrontRegardless()
        case .keep: break
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        statusFoil?.enabled = false
        placementTimer?.invalidate()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard audio?.busy == true else { return .terminateNow }
        guard !audio.finalizing else {
            let alert = NSAlert()
            alert.messageText = "녹음을 먼저 저장해 주세요."
            alert.informativeText = "저장 중인 녹음이 있어요. 저장이 끝나면 종료할 수 있어요."
            alert.window.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
            alert.runModal()
            return .terminateCancel
        }
        let alert = NSAlert()
        alert.messageText = "녹음을 버리고 종료할까요?"
        alert.addButton(withTitle: "녹음 계속")
        alert.addButton(withTitle: "버리고 종료")
        alert.window.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        Task {
            await audio.cancel()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
