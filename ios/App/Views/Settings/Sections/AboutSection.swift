//
//  AboutSection.swift
//  App
//

import TeumApple
import TeumCore
import SwiftUI
import WidgetKit

#if !EXTENSION

    struct AboutSection: View {
        @EnvironmentObject var languageManager: LanguageManager
        @EnvironmentObject var themeManager: ThemeManager
        @State private var showTutorial = false

        var body: some View {
            Section(NSLocalizedString("settings_section_about", comment: "")) {
                Link(destination: URL(string: "https://github.com/2lab-ai/Teum")!) {
                    HStack {
                        Text("GitHub")
                        Spacer()
                        Text("2lab-ai/Teum")
                            .foregroundColor(.blue)
                    }
                }

                Link(NSLocalizedString("settings_section_help_support", comment: ""), destination: TeumLinks.support)

                // Homepage link
                Link(destination: URL(string: "https://2lab.ai")!) {
                    HStack {
                        Text(NSLocalizedString("settings_homepage", comment: ""))
                        Spacer()
                        Text("♟ 2ˡᵃᵇ.ai")
                            .foregroundColor(.blue)
                    }
                }

                // Version info
                HStack {
                    Text(NSLocalizedString("settings_version", comment: ""))
                    Spacer()
                    Text(AppVersion.displayString())
                }

                // Tutorial
                Button(action: { showTutorial = true }, label: {
                    HStack {
                        Image(systemName: "questionmark.circle")
                        Text(NSLocalizedString("View Tutorial", comment: ""))
                    }
                })

                // Reset All Settings
                Button(action: { resetAllSettings() }, label: {
                    HStack {
                        Image(systemName: "arrow.clockwise")
                        Text(NSLocalizedString("settings_reset_all", comment: ""))
                    }
                    .foregroundColor(.red)
                })
            }
            .sheet(isPresented: $showTutorial) {
                OnboardingTutorialView(isReviewing: true)
            }
        }

        private func resetAllSettings() {
            let defaults = UserDefaults.appGroup ?? UserDefaults.standard

            UserDefaults.standard.removeObject(forKey: "teum.allowLinkPreviews")

            // Reset all user defaults
            for key in SharedSettingsKey.all {
                defaults.removeObject(forKey: key)
            }

            // Reset theme using ThemeManager from environment
            themeManager.resetToDefault()

            // Reload widget timelines
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

#endif
