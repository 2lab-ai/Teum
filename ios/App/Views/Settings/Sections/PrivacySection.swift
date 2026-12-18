//
//  PrivacySection.swift
//  App
//

import TeumApple
import SwiftUI

#if !EXTENSION

    enum TeumLinks {
        static let privacy = URL(string: "https://github.com/2lab-ai/Teum/blob/main/store/site/PRIVACY.md")!
        static let support = URL(string: "https://github.com/2lab-ai/Teum/blob/main/store/site/SUPPORT.md")!
    }

    struct PrivacySection: View {
        @AppStorage("teum.allowLinkPreviews") private var allowLinkPreviews = false

        var body: some View {
            Section(NSLocalizedString("settings_section_privacy", comment: "")) {
                Toggle(isOn: $allowLinkPreviews) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("settings.link_previews")
                        Text("settings.link_previews.notice")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Link(
                    NSLocalizedString("settings_privacy_policy", comment: ""),
                    destination: TeumLinks.privacy
                )
            }
        }
    }

#endif
