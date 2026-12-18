//
//  HelpSection.swift
//  App
//

import TeumApple
import SwiftUI

#if !EXTENSION

    // MARK: - Help & Support Settings Section

    struct HelpSection: View {
        @EnvironmentObject var languageManager: LanguageManager
        @State private var showTutorial = false
        @State private var showWidgetSetupGuide = false

        var body: some View {
            Section(NSLocalizedString("settings_section_help_support", comment: "")) {
                // Tutorial
                Button(action: { showTutorial = true }, label: {
                    HStack {
                        Image(systemName: "book.fill")
                        Text(NSLocalizedString("View Tutorial", comment: ""))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                })

                // Widget Setup Guide
                Button(action: { showWidgetSetupGuide = true }, label: {
                    HStack {
                        Image(systemName: "square.stack.3d.up.fill")
                        Text(NSLocalizedString("home_how_to_add_widgets", comment: ""))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                })
            }
            .sheet(isPresented: $showTutorial) {
                OnboardingTutorialView(isReviewing: true)
            }
            .sheet(isPresented: $showWidgetSetupGuide) {
                WidgetSetupGuideView()
            }
        }
    }

#endif
