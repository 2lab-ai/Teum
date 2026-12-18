//
//  GitHubSection.swift
//  App
//

import TeumApple
import SwiftUI

#if !EXTENSION

    struct GitHubSection: View {
        @EnvironmentObject var languageManager: LanguageManager

        var body: some View {
            Group {
                // GitHub Sync
                #if os(iOS)
                    GitHubSyncSettingsView()
                #endif
            }
        }
    }

#endif
