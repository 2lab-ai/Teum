import AppKit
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

private struct ScreenLayout {
    let screen: NSScreen

    static var current: ScreenLayout {
        ScreenLayout(screen: NSScreen.screens.first ?? NSScreen.main!)
    }

    var notch: CGFloat {
        guard screen.safeAreaInsets.top > 0,
              let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return 0 }
        return max(0, right.minX - left.maxX)
    }

    var width: CGFloat { screen.frame.width }
    var height: CGFloat { screen.frame.maxY - screen.visibleFrame.minY }

    var properties: [String: Any] {
        ["platform": "macOS", "notchWidth": notch, "topInset": screen.safeAreaInsets.top,
         "maxWidth": width, "maxHeight": height]
    }

    func frame(_ requested: NSSize) -> NSRect {
        let w = min(max(requested.width.rounded(), 120), width)
        let h = min(max(requested.height.rounded(), 32), height)
        return NSRect(x: (screen.frame.midX - w / 2).rounded(), y: screen.frame.maxY - h, width: w, height: h)
    }
}

@main
@MainActor
final class Teum: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    private let page = Bundle.main.resourceURL!.appendingPathComponent("ui/index.html").standardizedFileURL
    private var web: IslandWebView!
    private var panel: IslandPanel!
    private var status: NSStatusItem!
    private var audio: Audio!
    private var engine: Engine!
    private var chooser: NSOpenPanel?
    private var calendarDialog: NSSavePanel?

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
        let layout = ScreenLayout.current
        let rect = layout.frame(NSSize(width: 240 + layout.notch, height: max(38, layout.screen.safeAreaInsets.top) + 6))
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
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let bootstrap = try JSONSerialization.data(withJSONObject: layout.properties)
        let source = "window.teumHost = " + String(decoding: bootstrap, as: UTF8.self)
        config.userContentController.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.add(self, name: "teum")
        web = IslandWebView(frame: NSRect(origin: .zero, size: rect.size), configuration: config)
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
        panel.orderFrontRegardless()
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
                let rect = ScreenLayout.current.frame(NSSize(width: w, height: h))
                panel.setFrame(rect, display: true)
            case "show": panel.makeKeyAndOrderFront(nil)
            case "hide": panel.orderOut(nil)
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
            audio.handle(action: action, name: request["name"] as? String, complete: send)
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
        status.button?.image = NSImage(systemSymbolName: "square.and.pencil", accessibilityDescription: "Teum")
        status.button?.toolTip = "Teum"
        let menu = NSMenu()
        for (title, action) in [("Teum 열기", "open"), ("새 노트", "new"), ("음성 메모", "voice"),
                                ("검색", "search"), ("접기", "close"), ("숨기기", "hide")] {
            let item = menu.addItem(withTitle: title, action: #selector(command(_:)), keyEquivalent: "")
            item.representedObject = action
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

    @objc private func openHelp(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, ["PRIVACY", "SUPPORT"].contains(name),
              let url = URL(string: "https://github.com/2lab-ai/Teum/blob/main/store/site/\(name).md") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func command(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? String else { return }
        if action == "hide" { panel.orderOut(nil) } else { show(action) }
    }

    private func show(_ action: String) {
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(web)
        web.callAsyncJavaScript("window.teumShow(action)", arguments: ["action": action],
                                 in: nil, in: .page, completionHandler: nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if panel != nil { show("open") }
        return true
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        guard let panel, let web, !NSScreen.screens.isEmpty else { return }
        let layout = ScreenLayout.current
        panel.setFrame(layout.frame(panel.frame.size), display: true)
        web.callAsyncJavaScript("window.teumHost = info; window.dispatchEvent(new Event('teumHostChanged'))",
                                 arguments: ["info": layout.properties], in: nil, in: .page, completionHandler: nil)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard audio?.busy == true else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "녹음을 버리고 종료할까요?"
        alert.addButton(withTitle: "녹음 계속")
        alert.addButton(withTitle: "버리고 종료")
        alert.window.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        audio.cancel()
        return .terminateNow
    }
}
