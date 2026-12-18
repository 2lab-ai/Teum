@testable import TeumApple
import Combine
@testable import Mono
import SwiftUI
import Testing
import UIKit

struct ThemeManagerTests {
    // MARK: - Theme Persistence Tests

    @Test("Color scheme persists across instances")
    func persistColorScheme() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = ThemeManager(userDefaults: defaults)

        // Test Light theme persistence
        manager.setColorScheme(.light)
        var reloaded = ThemeManager(userDefaults: defaults)
        #expect(reloaded.colorScheme == .light)

        // Test Dark theme persistence
        manager.setColorScheme(.dark)
        reloaded = ThemeManager(userDefaults: defaults)
        #expect(reloaded.colorScheme == .dark)

        // Test System (nil) theme persistence
        manager.setColorScheme(nil)
        reloaded = ThemeManager(userDefaults: defaults)
        #expect(reloaded.colorScheme == nil)
    }

    // MARK: - Theme Switching Tests

    @Test("Theme switching updates colorScheme property")
    func themeSwitching() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = ThemeManager(userDefaults: defaults)

        // Initial state should be system (nil)
        #expect(manager.colorScheme == nil)

        // Switch to Light
        manager.setColorScheme(.light)
        #expect(manager.colorScheme == .light)

        // Switch to Dark
        manager.setColorScheme(.dark)
        #expect(manager.colorScheme == .dark)

        // Switch back to System
        manager.setColorScheme(nil)
        #expect(manager.colorScheme == nil)
    }

    @Test("Theme switching saves to UserDefaults")
    func themeSavingToDefaults() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = ThemeManager(userDefaults: defaults)
        let key = "preferredColorScheme"

        // Test Light theme saves as "light"
        manager.setColorScheme(.light)
        #expect(defaults.string(forKey: key) == "light")

        // Test Dark theme saves as "dark"
        manager.setColorScheme(.dark)
        #expect(defaults.string(forKey: key) == "dark")

        // Test System theme removes the key
        manager.setColorScheme(nil)
        #expect(defaults.string(forKey: key) == nil)
    }

    // MARK: - Default Values Tests

    @Test("Default values are correct")
    func defaultValues() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = ThemeManager(userDefaults: defaults)

        // Default color scheme should be nil (system)
        #expect(manager.colorScheme == nil)
    }

    @Test("Reset to default clears all settings")
    func testResetToDefault() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = ThemeManager(userDefaults: defaults)

        // Set custom values
        manager.setColorScheme(.dark)

        // Reset to defaults
        manager.resetToDefault()

        // Verify settings are cleared
        #expect(manager.colorScheme == nil)
        #expect(defaults.string(forKey: "preferredColorScheme") == nil)
    }

    // MARK: - @Published Property Tests

    @Test("Published properties trigger updates")
    func publishedPropertyUpdates() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = ThemeManager(userDefaults: defaults)

        var colorSchemeChanges = 0

        let cancellable1 = manager.$colorScheme.sink { _ in
            colorSchemeChanges += 1
        }

        // Initial subscription counts as 1 change
        #expect(colorSchemeChanges == 1)

        // Change color scheme
        manager.setColorScheme(.dark)
        #expect(colorSchemeChanges == 2)

        // Clean up
        cancellable1.cancel()
    }

    // MARK: - Color Value Tests

    @Test("Semantic colors work in light and dark modes")
    func semanticColors() throws {
        // Test that our semantic colors exist and have different values in light/dark
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        let darkTraits = UITraitCollection(userInterfaceStyle: .dark)

        // Background colors
        let bgLight = UIColor.systemBackground.resolvedColor(with: lightTraits)
        let bgDark = UIColor.systemBackground.resolvedColor(with: darkTraits)

        var lr: CGFloat = 0, lg: CGFloat = 0, lb: CGFloat = 0, la: CGFloat = 0
        var dr: CGFloat = 0, dg: CGFloat = 0, db: CGFloat = 0, da: CGFloat = 0

        bgLight.getRed(&lr, green: &lg, blue: &lb, alpha: &la)
        bgDark.getRed(&dr, green: &dg, blue: &db, alpha: &da)

        // Light mode should have white-ish background (high RGB values)
        #expect(lr > 0.9 && lg > 0.9 && lb > 0.9)

        // Dark mode should have dark background (low RGB values)
        #expect(dr < 0.2 && dg < 0.2 && db < 0.2)

        // Foreground/Label colors
        let labelLight = UIColor.label.resolvedColor(with: lightTraits)
        let labelDark = UIColor.label.resolvedColor(with: darkTraits)

        labelLight.getRed(&lr, green: &lg, blue: &lb, alpha: &la)
        labelDark.getRed(&dr, green: &dg, blue: &db, alpha: &da)

        // Light mode should have dark text (low RGB values)
        #expect(lr < 0.2 && lg < 0.2 && lb < 0.2)

        // Dark mode should have light text (high RGB values)
        #expect(dr > 0.8 && dg > 0.8 && db > 0.8)
    }

    // MARK: - Edge Cases Tests

    @Test("Handles invalid UserDefaults data gracefully")
    func invalidUserDefaultsData() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!

        // Set invalid color scheme value
        defaults.set("invalid_scheme", forKey: "preferredColorScheme")

        // Manager should handle gracefully and use defaults
        let manager = ThemeManager(userDefaults: defaults)

        // Should fall back to nil (system) for invalid scheme
        #expect(manager.colorScheme == nil)
    }

    @Test("Multiple managers share same UserDefaults")
    func multipleManagersShareState() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!

        let manager1 = ThemeManager(userDefaults: defaults)
        let manager2 = ThemeManager(userDefaults: defaults)

        // Change in manager1
        manager1.setColorScheme(.dark)

        // Manager2 created after should have the same value
        let manager3 = ThemeManager(userDefaults: defaults)
        #expect(manager3.colorScheme == .dark)

        // Note: manager2 won't automatically update since it's not observing UserDefaults changes
        // This is expected behavior - each manager instance maintains its own state
    }

    // MARK: - Integration Tests

    @Test("Theme changes work with SwiftUI color scheme")
    func swiftUIColorSchemeIntegration() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let manager = ThemeManager(userDefaults: defaults)

        // Test that colorScheme values match SwiftUI expectations
        manager.setColorScheme(.light)
        #expect(manager.colorScheme == ColorScheme.light)

        manager.setColorScheme(.dark)
        #expect(manager.colorScheme == ColorScheme.dark)

        manager.setColorScheme(nil)
        #expect(manager.colorScheme == nil)
    }
}
