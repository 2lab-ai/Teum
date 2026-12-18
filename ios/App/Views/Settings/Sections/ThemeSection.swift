//
//  ThemeSection.swift
//  App
//

import TeumApple
import SwiftUI
import WidgetKit

#if !EXTENSION

    struct ThemeSection: View {
        @EnvironmentObject var themeManager: ThemeManager
        @EnvironmentObject var languageManager: LanguageManager

        var body: some View {
            Group {
                // Theme selection
                Section(NSLocalizedString("settings_section_theme", comment: "")) {
                    // Color Scheme Toggle
                    HStack {
                        Text(NSLocalizedString("settings_appearance", comment: ""))
                        Spacer()
                        Picker("", selection: Binding<Int>(
                            get: {
                                switch themeManager.colorScheme {
                                case .light: 1
                                case .dark: 2
                                default: 0
                                }
                            },
                            set: { value in
                                switch value {
                                case 1: themeManager.setColorScheme(.light)
                                case 2: themeManager.setColorScheme(.dark)
                                default: themeManager.setColorScheme(nil)
                                }
                            }
                        )) {
                            Text(NSLocalizedString("settings_theme_system", comment: "")).tag(0)
                            Text(NSLocalizedString("settings_theme_light", comment: "")).tag(1)
                            Text(NSLocalizedString("settings_theme_dark", comment: "")).tag(2)
                        }
                        .pickerStyle(.segmented)
                    }
                }
            }
        }
    }

#endif
