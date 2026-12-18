@testable import TeumApple
import SwiftUI
import XCTest

final class ThemeManagerTests: XCTestCase {
    private func makeDefaults() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: "ThemeManagerTests_\(UUID().uuidString)"))
    }

    func testColorSchemePersistsAcrossLaunches() throws {
        let defaults = try makeDefaults()
        let mgr = ThemeManager(userDefaults: defaults)
        XCTAssertNil(mgr.colorScheme)

        mgr.setColorScheme(.dark)
        XCTAssertEqual(ThemeManager(userDefaults: defaults).colorScheme, .dark)

        mgr.setColorScheme(.light)
        XCTAssertEqual(ThemeManager(userDefaults: defaults).colorScheme, .light)

        mgr.setColorScheme(nil)
        XCTAssertNil(ThemeManager(userDefaults: defaults).colorScheme)
    }

    func testResetReturnsToSystemScheme() throws {
        let defaults = try makeDefaults()
        let mgr = ThemeManager(userDefaults: defaults)
        mgr.setColorScheme(.dark)
        mgr.resetToDefault()
        XCTAssertNil(mgr.colorScheme)
        XCTAssertNil(ThemeManager(userDefaults: defaults).colorScheme)
    }
}
