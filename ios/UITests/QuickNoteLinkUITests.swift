import XCTest

/// `.prd/01-spec.md` A4: tapping the day widget's quick-note area puts the cursor in the note
/// input within 2 seconds. The widget opens `teum://quicknote` (TeumCore `DeepLink.quickNote`);
/// these tests open the same link, so they run without a widget on the home screen.
///
/// Runs with `make test`. When xcodebuild cannot start UI tests on this Mac,
/// `Scripts/run-ui-tests-direct.sh` runs the same tests (`.prd/04-verification.md`).
final class QuickNoteLinkUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// The app is open on another tab (here: home) when the link arrives.
    @MainActor
    func testQuickNoteLinkFromAnotherTabPutsTheCursorInTheNoteInputWithinTwoSeconds() throws {
        let app = launchedApp()
        try assertLinkPutsTheCursorInTheNoteInputWithinTwoSeconds(app)
    }

    /// The user left the app on the notes tab and taps the widget from the home screen: the notes
    /// tab is already there, so nothing about it appears anew.
    @MainActor
    func testQuickNoteLinkWhileInBackgroundOnTheNotesTabPutsTheCursorInTheNoteInputWithinTwoSeconds() throws {
        let app = launchedApp()
        app.tabBars.buttons.element(boundBy: 2).tap()
        XCTAssertTrue(app.textFields["quickNote.input"].waitForExistence(timeout: 5), "the notes tab is open")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5), "the app is in the background")
        try assertLinkPutsTheCursorInTheNoteInputWithinTwoSeconds(app)
    }

    /// The input once gave up the keyboard on the first refresh after a keystroke, so only one
    /// syllable could be typed. Type in two parts: the second needs the cursor to have stayed.
    @MainActor
    func testTheCursorStaysWhileTypingInTheQuickNoteAndTheEditor() throws {
        let app = launchedApp()
        app.tabBars.buttons.element(boundBy: 2).tap()
        let input = app.textFields["quickNote.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("오늘")
        usleep(700_000)
        XCTAssertTrue(Self.hasCursor(input), "the cursor is still in the quick note after a keystroke")
        input.typeText(" 하원은 내가")
        XCTAssertEqual(input.value as? String, "오늘 하원은 내가")
        app.buttons["quickNote.submit"].tap()

        XCTAssertTrue(app.staticTexts["오늘 하원은 내가"].firstMatch.waitForExistence(timeout: 5), "the note is in the list")
        app.navigationBars.buttons.element(boundBy: 1).tap()
        let editor = app.textViews["editor.input"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("병원")
        usleep(700_000)
        XCTAssertTrue(Self.hasCursor(editor), "the cursor is still in the editor after a keystroke")
        editor.typeText(" 예약")
        XCTAssertEqual(editor.value as? String, "병원 예약")
    }

    @MainActor
    private func launchedApp() -> XCUIApplication {
        let app = XCUIApplication()
        // On a device a fresh install opens on the first-run tutorial instead of the tabs.
        // A user who reaches the widget has finished it.
        app.launchArguments += ["-hasCompletedTutorial", "YES"]
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10), "the app's tabs appear")
        return app
    }

    @MainActor
    private func assertLinkPutsTheCursorInTheNoteInputWithinTwoSeconds(_ app: XCUIApplication) throws {
        let input = app.textFields["quickNote.input"]
        let openInTeum = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"]
        // Opened through the system, as the widget does. `app.open` would instead block until the
        // app is idle (its animations finished), and that wait would count toward the 2 seconds.
        var start = Date()
        XCUIDevice.shared.system.open(URL(string: "teum://quicknote")!)

        // Opened from outside the app (not from its widget), iOS may first ask "Open in Teum?".
        // The widget path has no such question, so the 2 seconds start at the tap that answers it.
        // The input counts only with the app in front: in the background test it already exists.
        let inFront = { app.state == .runningForeground }
        let firstScreen = Self.firstMoment(within: 3) { openInTeum.exists || (inFront() && input.exists) }
        XCTAssertNotNil(firstScreen, "the quick-note input (or iOS's open question) appears")
        if openInTeum.exists {
            start = Date()
            openInTeum.tap()
        }

        let cursorAt = Self.firstMoment(within: 3) { inFront() && input.exists && Self.hasCursor(input) }
        let cursor = try XCTUnwrap(cursorAt, "the quick-note input appears with the cursor in it")
        let elapsed = cursor.timeIntervalSince(start)
        print("A4 tap-to-cursor (\(name)): \(String(format: "%.2f", elapsed)) s")
        XCTAssertLessThanOrEqual(elapsed, 2, "within 2 seconds of the tap")
        // The cursor stays: a tab that finishes sliding in must not take it away again.
        usleep(500_000)
        XCTAssertTrue(Self.hasCursor(input), "the cursor is still in the quick-note input half a second later")
    }

    /// Whether `element` holds the text cursor. The software keyboard is no proof of it: with the
    /// simulator's hardware keyboard connected, iOS does not show the software keyboard.
    private static func hasCursor(_ element: XCUIElement) -> Bool {
        (element.value(forKey: "hasKeyboardFocus") as? Bool) ?? false
    }

    /// The first moment `condition` holds, checked about every 50 ms, or nil after `seconds`.
    /// `waitForExistence` makes its first check only after a second, which would add up to a
    /// second per wait to the time this test measures.
    private static func firstMoment(within seconds: TimeInterval, _ condition: () -> Bool) -> Date? {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            if condition() { return Date() }
            usleep(50000)
        } while Date() < deadline
        return nil
    }
}
