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
        @StateObject private var subscriptionManager = SubscriptionManager.shared
        @State private var versionTapCount: Int = 0
        @State private var showTestMenu = false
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
                    if versionTapCount > 0 {
                        Text("(\(versionTapCount))")
                            .font(.caption)
                            .foregroundColor(.gray)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    versionTapCount += 1
                    if versionTapCount >= 10 {
                        showTestMenu = true
                        versionTapCount = 0
                    }
                }

                // Tutorial
                Button(action: { showTutorial = true }, label: {
                    HStack {
                        Image(systemName: "questionmark.circle")
                        Text(NSLocalizedString("View Tutorial", comment: ""))
                    }
                })

                // Plus Subscription
                NavigationLink(destination: PlusSubscriptionView()) {
                    HStack {
                        Image(systemName: "crown.fill")
                            .foregroundColor(.purple)
                        Text(NSLocalizedString("vip_subscription", comment: ""))
                        Spacer()
                        if subscriptionManager.plusStatus.hasAccess {
                            Text("Active")
                                .font(.caption)
                                .foregroundColor(.green)
                        }
                    }
                }

                // Mock Purchase Reset Button
                #if DEBUG && targetEnvironment(simulator)
                    Button(action: {
                        subscriptionManager.resetMockPurchases()
                        // Show a confirmation
                        let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
                        impactFeedback.impactOccurred()
                    }, label: {
                        HStack {
                            Image(systemName: "trash.fill")
                            Text("Reset Mock Purchases")
                        }
                        .foregroundColor(.orange)
                    })
                #endif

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
            #if DEBUG
            .sheet(isPresented: $showTestMenu) {
                    TestMenuView()
                }
            #endif
        }

        private func resetAllSettings() {
            let defaults = UserDefaults.appGroup!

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
