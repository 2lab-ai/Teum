//
//  PrivacySection.swift
//  App
//

import TeumApple
import SwiftUI

#if !EXTENSION

    // MARK: - Privacy Settings Section

    struct PrivacySection: View {
        @EnvironmentObject var languageManager: LanguageManager

        var body: some View {
            Section(NSLocalizedString("settings_section_privacy", comment: "")) {
                Link(
                    NSLocalizedString("settings_privacy_policy", comment: ""),
                    destination: URL(string: "https://dosi.dev/mono/privacy")!
                )
            }
        }
    }

#endif
