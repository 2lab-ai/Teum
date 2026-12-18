//
//  LanguageSection.swift
//  App
//

import TeumApple
import SwiftUI

#if !EXTENSION

    struct LanguageSection: View {
        @EnvironmentObject var languageManager: LanguageManager

        let languages = [
            ("English", "en"),
            ("한국어", "ko"),
        ]

        var body: some View {
            Section(header: Text(NSLocalizedString("settings_language", comment: ""))) {
                Picker(
                    NSLocalizedString("settings_select_language", comment: "Select Language"),
                    selection: Binding<String>(
                        get: {
                            languageManager.currentLanguage
                        },
                        set: { newCode in
                            if newCode != languageManager.currentLanguage {
                                // Provide haptic feedback for language change
                                let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
                                impactFeedback.impactOccurred()

                                languageManager.setLanguage(newCode)
                            }
                        }
                    )
                ) {
                    ForEach(languages, id: \.1) { title, code in
                        Text(title).tag(code)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
    }

#endif
