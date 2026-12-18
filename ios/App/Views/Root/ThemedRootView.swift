//
//  ThemedRootView.swift
//  App
//
//  A wrapper view that properly observes and applies theme changes
//

import TeumApple
import SwiftUI

struct ThemedRootView: View {
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var languageManager: LanguageManager
    let hasCompletedTutorial: Bool
    let isSimulator: Bool

    var body: some View {
        Group {
            if !hasCompletedTutorial, !isSimulator {
                OnboardingTutorialView()
            } else {
                ContentView()
            }
        }
        .environment(\.locale, languageManager.locale)
        .preferredColorScheme(themeManager.colorScheme)
        .onReceive(themeManager.$colorScheme) { newScheme in
            #if DEBUG
                // Debug logging for theme changes
                MonoLogger.userInterface.debug("[ThemedRootView] Theme changed to: \(String(describing: newScheme))")
            #endif
        }
    }
}
