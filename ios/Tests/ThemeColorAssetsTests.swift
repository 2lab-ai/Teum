@testable import Mono
import SwiftUI
import Testing
import UIKit

struct ThemeColorAssetsTests {
    // MARK: - Asset Catalog Color Tests

    @Test("Verify all semantic colors exist in Assets.xcassets")
    func semanticColorsExist() throws {
        // List of semantic color names that should exist in our Assets
        let semanticColors = [
            "AccentColor",
            "backgroundPrimary",
            "backgroundSecondary",
            "textPrimary",
            "textSecondary",
        ]

        for colorName in semanticColors {
            let color = UIColor(named: colorName)
            #expect(color != nil, "Color '\(colorName)' should exist in Assets.xcassets")
        }
    }

    @Test("Verify colors have light and dark variants")
    func colorVariants() throws {
        let colorNames = ["backgroundPrimary", "backgroundSecondary", "textPrimary"]

        for colorName in colorNames {
            guard let color = UIColor(named: colorName) else {
                Issue.record("Color '\(colorName)' not found")
                continue
            }

            // Get light variant
            let lightColor = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            var lr: CGFloat = 0, lg: CGFloat = 0, lb: CGFloat = 0, la: CGFloat = 0
            lightColor.getRed(&lr, green: &lg, blue: &lb, alpha: &la)

            // Get dark variant
            let darkColor = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
            var dr: CGFloat = 0, dg: CGFloat = 0, db: CGFloat = 0, da: CGFloat = 0
            darkColor.getRed(&dr, green: &dg, blue: &db, alpha: &da)

            // Colors should be different in light and dark modes
            let isDifferent = abs(lr - dr) > 0.1 || abs(lg - dg) > 0.1 || abs(lb - db) > 0.1
            #expect(isDifferent, "Color '\(colorName)' should have different values in light and dark modes")
        }
    }

    @Test("Background colors follow light/dark convention")
    func backgroundColorConvention() throws {
        // Light Theme: White background, Dark text
        // Dark Theme: Dark background, Light text

        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        let darkTraits = UITraitCollection(userInterfaceStyle: .dark)

        // Test system background
        let bgLight = UIColor.systemBackground.resolvedColor(with: lightTraits)
        let bgDark = UIColor.systemBackground.resolvedColor(with: darkTraits)

        var lr: CGFloat = 0, lg: CGFloat = 0, lb: CGFloat = 0, la: CGFloat = 0
        var dr: CGFloat = 0, dg: CGFloat = 0, db: CGFloat = 0, da: CGFloat = 0

        bgLight.getRed(&lr, green: &lg, blue: &lb, alpha: &la)
        bgDark.getRed(&dr, green: &dg, blue: &db, alpha: &da)

        // Light mode: white-ish background (brightness > 0.9)
        let lightBrightness = (lr + lg + lb) / 3.0
        #expect(lightBrightness > 0.9, "Light mode background should be bright (white-ish)")

        // Dark mode: dark background (brightness < 0.2)
        let darkBrightness = (dr + dg + db) / 3.0
        #expect(darkBrightness < 0.2, "Dark mode background should be dark (black-ish)")
    }

    @Test("Text colors follow light/dark convention")
    func textColorConvention() throws {
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        let darkTraits = UITraitCollection(userInterfaceStyle: .dark)

        // Test label/text colors
        let labelLight = UIColor.label.resolvedColor(with: lightTraits)
        let labelDark = UIColor.label.resolvedColor(with: darkTraits)

        var lr: CGFloat = 0, lg: CGFloat = 0, lb: CGFloat = 0, la: CGFloat = 0
        var dr: CGFloat = 0, dg: CGFloat = 0, db: CGFloat = 0, da: CGFloat = 0

        labelLight.getRed(&lr, green: &lg, blue: &lb, alpha: &la)
        labelDark.getRed(&dr, green: &dg, blue: &db, alpha: &da)

        // Light mode: dark text (brightness < 0.2)
        let lightBrightness = (lr + lg + lb) / 3.0
        #expect(lightBrightness < 0.2, "Light mode text should be dark (black-ish)")

        // Dark mode: light text (brightness > 0.8)
        let darkBrightness = (dr + dg + db) / 3.0
        #expect(darkBrightness > 0.8, "Dark mode text should be bright (white-ish)")
    }

    @Test("Secondary text colors have proper contrast")
    func secondaryTextContrast() throws {
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        let darkTraits = UITraitCollection(userInterfaceStyle: .dark)

        // Secondary text should be less prominent but still readable
        let secondaryLight = UIColor.secondaryLabel.resolvedColor(with: lightTraits)
        let secondaryDark = UIColor.secondaryLabel.resolvedColor(with: darkTraits)

        var lr: CGFloat = 0, lg: CGFloat = 0, lb: CGFloat = 0, la: CGFloat = 0
        var dr: CGFloat = 0, dg: CGFloat = 0, db: CGFloat = 0, da: CGFloat = 0

        secondaryLight.getRed(&lr, green: &lg, blue: &lb, alpha: &la)
        secondaryDark.getRed(&dr, green: &dg, blue: &db, alpha: &da)

        // secondaryLabel is translucent: judge it as drawn on white (light) and black (dark).
        // Light mode: grayish dark (0.3 < brightness < 0.6)
        let lightBrightness = (lr + lg + lb) / 3.0 * la + (1 - la)
        #expect(lightBrightness > 0.3 && lightBrightness < 0.6,
                "Light mode secondary text should be grayish")

        // Dark mode: grayish light (0.4 < brightness < 0.7)
        let darkBrightness = (dr + dg + db) / 3.0 * da
        #expect(darkBrightness > 0.4 && darkBrightness < 0.7,
                "Dark mode secondary text should be grayish light")
    }

    @Test("Accent colors are vibrant and consistent")
    func testAccentColors() throws {
        // Test default accent colors used in the app
        let accentColors: [(name: String, color: Color)] = [
            ("Blue", .blue),
            ("Purple", .purple),
            ("Pink", .pink),
            ("Red", .red),
            ("Orange", .orange),
            ("Yellow", .yellow),
            ("Green", .green),
            ("Mint", .mint),
            ("Teal", .teal),
            ("Cyan", .cyan),
            ("Indigo", .indigo),
        ]

        for (name, color) in accentColors {
            let uiColor = UIColor(color)

            // Test in both light and dark modes
            for traits in [UITraitCollection(userInterfaceStyle: .light),
                           UITraitCollection(userInterfaceStyle: .dark)]
            {
                let resolved = uiColor.resolvedColor(with: traits)
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                resolved.getRed(&r, green: &g, blue: &b, alpha: &a)

                // Accent colors should be fully opaque
                #expect(a > 0.99, "\(name) accent color should be opaque")

                // At least one component should be vibrant (> 0.5)
                let maxComponent = max(r, g, b)
                #expect(maxComponent > 0.5, "\(name) accent color should be vibrant")
            }
        }
    }

    @Test("Color consistency across UI elements")
    func colorConsistency() throws {
        // Colors used in different UI elements should be consistent
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        let darkTraits = UITraitCollection(userInterfaceStyle: .dark)

        // Card backgrounds should be slightly different from main background
        let bgLight = UIColor.systemBackground.resolvedColor(with: lightTraits)
        let cardLight = UIColor.secondarySystemBackground.resolvedColor(with: lightTraits)

        var bgR: CGFloat = 0, bgG: CGFloat = 0, bgB: CGFloat = 0, bgA: CGFloat = 0
        var cardR: CGFloat = 0, cardG: CGFloat = 0, cardB: CGFloat = 0, cardA: CGFloat = 0

        bgLight.getRed(&bgR, green: &bgG, blue: &bgB, alpha: &bgA)
        cardLight.getRed(&cardR, green: &cardG, blue: &cardB, alpha: &cardA)

        // Card should be slightly different from background for depth
        let difference = abs(bgR - cardR) + abs(bgG - cardG) + abs(bgB - cardB)
        #expect(difference > 0.01, "Card background should be slightly different from main background")
        #expect(difference < 0.3, "Card background shouldn't be too different from main background")
    }
}
