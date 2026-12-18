//
//  TestMenuView.swift
//  App
//
import TeumApple
import SwiftUI

struct TestMenuView: View {
    @Environment(\.dismiss) var dismiss
    @StateObject private var subscriptionManager = SubscriptionManager.shared
    @State private var isVIPEnabled: Bool = false

    var body: some View {
        NavigationStack {
            List {
                Section("Testing Features") {
                    // Plus Activation Toggle
                    HStack {
                        Image(systemName: "crown.fill")
                            .foregroundColor(.purple)
                        Text(NSLocalizedString("vip_activation", comment: ""))
                        Spacer()
                        Toggle("", isOn: $isVIPEnabled)
                            .labelsHidden()
                            .onChange(of: isVIPEnabled) { _, newValue in
                                if newValue {
                                    activateVIP()
                                } else {
                                    deactivateVIP()
                                }
                            }
                    }
                    // Theme Preview
                    NavigationLink(destination: ThemePreviewView()) {
                        HStack {
                            Image(systemName: "paintbrush.fill")
                                .foregroundColor(.blue)
                            Text("Theme Preview")
                        }
                    }
                }
                Section("Debug Information") {
                    HStack {
                        Text(NSLocalizedString("vip_status", comment: ""))
                        Spacer()
                        Text(subscriptionManager.plusStatus.hasAccess ? "Active" : "Inactive")
                            .foregroundColor(subscriptionManager.plusStatus.hasAccess ? .green : Color("textSecondary"))
                    }
                    HStack {
                        Text(NSLocalizedString("build_configuration", comment: ""))
                        Spacer()
                        #if DEBUG
                            Text(NSLocalizedString("build_debug", comment: ""))
                                .foregroundColor(.orange)
                        #else
                            Text(NSLocalizedString("build_release", comment: ""))
                                .foregroundColor(.green)
                        #endif
                    }
                }
            }
            .navigationTitle(NSLocalizedString("navigation_test_menu", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(NSLocalizedString("button_done", comment: "")) {
                        dismiss()
                    }
                }
            }
            .onAppear {
                // Set initial toggle state based on current Plus status
                isVIPEnabled = subscriptionManager.plusStatus.hasAccess
            }
            .onReceive(subscriptionManager.$plusStatus) { newStatus in
                // Update toggle when Plus status changes
                isVIPEnabled = newStatus.hasAccess
            }
        }
    }

    @MainActor
    private func activateVIP() {
        // Force activate Plus for testing
        let userDefaults = UserDefaults.standard
        // Set new Plus status only (no legacy flags)
        let plusStatus = SubscriptionManager.PlusStatus.lifetime
        if let encoded = try? JSONEncoder().encode(plusStatus) {
            userDefaults.set(encoded, forKey: "plus.status")
        }
        // Also set mock purchases for good measure
        userDefaults.set(["mono.vip.lifetime"], forKey: "mock.purchased.products")
        userDefaults.synchronize()
        // Force reload Plus status
        NotificationCenter.default.post(name: .plusStatusChanged, object: nil)
        // Haptic feedback on main thread
        Task { @MainActor in
            let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
            impactFeedback.prepare()
            impactFeedback.impactOccurred()
        }
    }

    @MainActor
    private func deactivateVIP() {
        // Force deactivate Plus for testing
        let userDefaults = UserDefaults.standard
        // Clear Plus status only (no legacy flags)
        userDefaults.removeObject(forKey: "plus.status")
        // Clear mock purchases
        userDefaults.removeObject(forKey: "mock.purchased.products")
        userDefaults.synchronize()
        // Force reload Plus status
        NotificationCenter.default.post(name: .plusStatusChanged, object: nil)
        // Haptic feedback on main thread
        Task { @MainActor in
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.prepare()
            impactFeedback.impactOccurred()
        }
    }
}

struct TestMenuView_Previews: PreviewProvider {
    static var previews: some View {
        TestMenuView()
    }
}
