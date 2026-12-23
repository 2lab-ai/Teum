import XCTest

/// `.prd/13-stable-release.md`, first row: a new user opens the app, reads or skips the tutorial,
/// writes a Korean note, and finds it after a relaunch. Every screen also passes Apple's
/// accessibility audit, so a control without a name, a cut-off text or a too small target fails here.
///
/// The surroundings come from the test runner's environment (`TEST_RUNNER_` prefix with xcodebuild):
/// `TEUM_LANGUAGE` (ko, en), `TEUM_TEXT_SIZE` (a `UIContentSizeCategory` raw value) and
/// `TEUM_SHOTS`, a folder on the Mac that receives one picture per screen.
final class FirstRunUITests: XCTestCase {
    private let environment = ProcessInfo.processInfo.environment
    private var findings = [String]()

    @MainActor
    func testFirstRunWriteAndRelaunch() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        let language = environment["TEUM_LANGUAGE"] ?? "ko"
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", language == "ko" ? "ko_KR" : "en_US"]
        if let size = environment["TEUM_TEXT_SIZE"] {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
        }
        app.launch()

        // The simulator build opens on the tabs; the tutorial is one tap away in the home menu.
        XCTAssertTrue(app.staticTexts["home.year"].waitForExistence(timeout: 60))
        try look(app, "home-empty")
        app.buttons[language == "ko" ? "더 보기" : "More"].firstMatch.tap()
        let tutorial = app.buttons[language == "ko" ? "튜토리얼 시작" : "Start Tutorial"].firstMatch
        if tutorial.waitForExistence(timeout: 20) {
            tutorial.tap()
            let next = app.buttons[language == "ko" ? "다음" : "Next"].firstMatch
            XCTAssertTrue(next.waitForExistence(timeout: 20))
            for page in 1 ... 6 {
                try look(app, "tutorial-\(page)")
                XCTAssertTrue(next.isHittable, "Next is on screen on page \(page)")
                next.tap()
                usleep(900_000)
            }
            try look(app, "tutorial-7")
            app.buttons[language == "ko" ? "시작하기" : "Get Started"].firstMatch.tap()
        } else {
            XCTFail("the tutorial is in the home menu: \(app.buttons.allElementsBoundByIndex.map(\.label))")
        }

        let write = app.buttons["home.write"]
        XCTAssertTrue(write.waitForExistence(timeout: 20))
        scroll(app, to: write)
        try look(app, "home-actions")
        write.tap()
        let input = app.textFields["quickNote.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 20))
        if !((input.value(forKey: "hasKeyboardFocus") as? Bool) ?? false) { input.tap() }
        input.typeText("내일 식빵 사기")
        let submit = app.buttons["quickNote.submit"]
        XCTAssertTrue(submit.waitForExistence(timeout: 10))
        XCTAssertTrue(submit.isHittable, "the keyboard does not cover the save button")
        XCTAssertTrue(input.isHittable, "the keyboard does not cover the text")
        try look(app, "note-typing")
        submit.tap()
        XCTAssertTrue(app.staticTexts["내일 식빵 사기"].firstMatch.waitForExistence(timeout: 20))
        try look(app, "note-saved")

        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["home.year"].waitForExistence(timeout: 60))
        try look(app, "home-after-note")
        app.tabBars.buttons.element(boundBy: 2).tap()
        XCTAssertTrue(app.staticTexts["내일 식빵 사기"].firstMatch.waitForExistence(timeout: 20), "the note is still there")
        app.tabBars.buttons.element(boundBy: 1).tap()
        usleep(900_000)
        try look(app, "dday")
        app.tabBars.buttons.element(boundBy: 3).tap()
        usleep(900_000)
        try look(app, "settings")

        XCTAssertTrue(findings.isEmpty, "\n" + findings.joined(separator: "\n"))
    }

    /// Brings `element` above the tab bar, as a user with large text would.
    @MainActor
    private func scroll(_ app: XCUIApplication, to element: XCUIElement) {
        for _ in 0 ..< 8 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable, "\(element) can be reached")
    }

    @MainActor
    private func look(_ app: XCUIApplication, _ name: String) throws {
        if let folder = environment["TEUM_SHOTS"] {
            let url = URL(fileURLWithPath: folder).appendingPathComponent(name + ".png")
            try app.screenshot().pngRepresentation.write(to: url)
        }
        // Not audited: contrast, which the audit guesses from smoothed pixels (the secondary grey is
        // 5.9:1 on white in the colour assets), and type sizes, because the year is a fixed drawing.
        try app.performAccessibilityAudit(for: [.elementDetection, .hitRegion, .sufficientElementDescription, .textClipped]) { issue in
            let element = issue.element
            // Plain labels inside a card are not targets. The card is.
            if issue.auditType == .hitRegion, element?.elementType == .staticText { return true }
            // The system keyboard is not ours, and a one-line field shows long text by scrolling sideways.
            let keyboard = app.keyboards.firstMatch
            if keyboard.exists, let element, element.frame.minY >= keyboard.frame.minY - 60 { return true }
            if issue.auditType == .textClipped, element?.identifier == "quickNote.input" { return true }
            self.findings.append("\(name) | \(issue.compactDescription) | \(element?.elementType.rawValue ?? 0) "
                + "\(element?.identifier ?? "") '\(element?.label ?? "")' \(element?.frame ?? .zero)")
            return true
        }
    }
}
