import SwiftUI
import TeumCore
public class ThemeManager: ObservableObject {
    /// The app's accent color (the asset catalog's). The app has no screen to change it.
    public var accentColor: Color { Color.accentColor }
    @Published public var colorScheme: ColorScheme?

    private let colorSchemeKey = "preferredColorScheme"
    private let userDefaults: UserDefaults
    private let logger: ILogger

    public init(userDefaults: UserDefaults = UserDefaults.appGroup ?? UserDefaults.standard,
                logger: ILogger = ConsoleLogger())
    {
        self.userDefaults = userDefaults
        self.logger = logger

        // Load color scheme preference
        if let schemeString = userDefaults.string(forKey: colorSchemeKey) {
            switch schemeString {
            case "light":
                colorScheme = .light
                #if DEBUG
                    logger.debug("[ThemeManager] Loaded saved theme: light")
                #endif
            case "dark":
                colorScheme = .dark
                #if DEBUG
                    logger.debug("[ThemeManager] Loaded saved theme: dark")
                #endif
            default:
                colorScheme = nil // System default
                #if DEBUG
                    logger.debug("[ThemeManager] Loaded saved theme: system (unknown value: \(schemeString))")
                #endif
            }
        } else {
            colorScheme = nil // System default
            #if DEBUG
                logger.debug("[ThemeManager] No saved theme, using system default")
            #endif
        }
    }

    public func setColorScheme(_ scheme: ColorScheme?) {
        #if DEBUG
            logger.debug("[ThemeManager] Setting color scheme to: \(String(describing: scheme))")
        #endif
        colorScheme = scheme

        if let scheme {
            userDefaults.set(scheme == .light ? "light" : "dark", forKey: colorSchemeKey)
            #if DEBUG
                logger.debug("[ThemeManager] Saved to UserDefaults: \(scheme == .light ? "light" : "dark")")
            #endif
        } else {
            userDefaults.removeObject(forKey: colorSchemeKey)
            #if DEBUG
                logger.debug("[ThemeManager] Removed color scheme from UserDefaults (using system)")
            #endif
        }
        // synchronize() is deprecated and automatic in modern iOS
    }

    public func resetToDefault() {
        userDefaults.removeObject(forKey: colorSchemeKey)
        colorScheme = nil
    }
}
