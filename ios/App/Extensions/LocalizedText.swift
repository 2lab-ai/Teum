//
//  LocalizedText.swift
//  App
//
//  Created to fix language switching issues
//

import SwiftUI

/// A Text view that automatically updates when the app's language changes
public struct LocalizedText: View {
    @EnvironmentObject private var languageManager: LanguageManager
    private let key: String
    private let comment: String

    public init(_ key: String, comment: String = "") {
        self.key = key
        self.comment = comment
    }

    public var body: some View {
        Text(NSLocalizedString(key, comment: comment))
    }
}

/// A Label view that automatically updates when the app's language changes
public struct LocalizedLabel: View {
    @EnvironmentObject private var languageManager: LanguageManager
    private let titleKey: String
    private let systemImage: String

    public init(_ titleKey: String, systemImage: String) {
        self.titleKey = titleKey
        self.systemImage = systemImage
    }

    public var body: some View {
        Label {
            Text(NSLocalizedString(titleKey, comment: ""))
        } icon: {
            Image(systemName: systemImage)
        }
    }
}

// Extension to make it easier to use in existing code
extension View {
    /// Forces a view refresh when language changes
    func refreshOnLanguageChange() -> some View {
        modifier(LanguageRefreshModifier())
    }
}

struct LanguageRefreshModifier: ViewModifier {
    @EnvironmentObject private var languageManager: LanguageManager
    @State private var refreshToggle = false

    func body(content: Content) -> some View {
        content
            .id(refreshToggle)
            .onChange(of: languageManager.refreshID) { _, _ in
                // Force view refresh by toggling the boolean
                // This is more memory efficient than creating new UUIDs
                refreshToggle.toggle()
            }
    }
}
