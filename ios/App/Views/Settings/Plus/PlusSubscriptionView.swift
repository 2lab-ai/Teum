//
//  PlusSubscriptionView.swift
//  App
//
//  Plus Subscription purchase interface (Plus only for now)
//

import TeumApple
import StoreKit
import SwiftUI

struct PlusSubscriptionView: View {
    @StateObject private var subscriptionManager = SubscriptionManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var selectedProduct: Product?
    @State private var isPurchasing = false
    @State private var showError = false
    @State private var errorMessage = ""

    #if DEBUG && targetEnvironment(simulator)
        @State private var selectedMockProductID: String?
    #endif

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 24) {
                    // Header
                    PlusHeaderView()

                    // Current Status (if applicable)
                    // Only show current status if user actually has VIP access
                    // Check both the status and actual verification
                    if subscriptionManager.plusStatus.hasAccess {
                        CurrentPlusStatusView(status: subscriptionManager.plusStatus)
                    }

                    // Features
                    PlusFeaturesListView()

                    // Pricing Options
                    #if DEBUG && targetEnvironment(simulator)
                        // Show mock products in simulator
                        MockPlusPricingSection(
                            selectedProductID: $selectedMockProductID
                        )
                    #else
                        if !subscriptionManager.products.isEmpty {
                            PlusPricingSection(
                                products: subscriptionManager.products,
                                selectedProduct: $selectedProduct
                            )
                        } else if subscriptionManager.isLoadingProducts {
                            VStack(spacing: 8) {
                                ProgressView()
                                Text(NSLocalizedString("settings.vip.loading_pricing", comment: ""))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding()
                        } else {
                            // No products loaded
                            VStack(spacing: 12) {
                                Image(systemName: "exclamationmark.triangle")
                                    .font(.largeTitle)
                                    .foregroundColor(.orange)

                                Text(NSLocalizedString("settings.vip.unable_load_plans", comment: ""))
                                    .font(.headline)

                                Text(NSLocalizedString("settings.vip.check_connection", comment: ""))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.center)

                                Button(NSLocalizedString("settings.vip.retry", comment: "")) {
                                    Task {
                                        await subscriptionManager.loadProducts()
                                    }
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding()
                        }
                    #endif

                    // CTA Button
                    if !subscriptionManager.plusStatus.hasAccess {
                        #if DEBUG && targetEnvironment(simulator)
                            MockPlusActionButton(
                                selectedProductID: selectedMockProductID,
                                isPurchasing: $isPurchasing,
                                onPurchase: handleMockPurchase
                            )
                        #else
                            PlusActionButton(
                                selectedProduct: selectedProduct,
                                isPurchasing: $isPurchasing,
                                onPurchase: handlePurchase
                            )
                        #endif
                    }

                    // Terms
                    PlusTermsView()
                }
                .padding()
            }
            .navigationTitle("vip_title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("button_close") {
                        dismiss()
                    }
                }

                if !subscriptionManager.plusStatus.hasAccess {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(NSLocalizedString("settings.vip.restore", comment: "")) {
                            Task {
                                await restorePurchases()
                            }
                        }
                    }
                }
            }
        }
        .task {
            await subscriptionManager.loadProducts()
        }
        .alert(NSLocalizedString("settings.vip.purchase_error", comment: ""), isPresented: $showError) {
            Button(NSLocalizedString("button_ok", comment: "")) {
                showError = false
            }
        } message: {
            Text(errorMessage)
        }
    }

    private func handlePurchase() {
        guard let product = selectedProduct else { return }

        Task {
            isPurchasing = true
            defer { isPurchasing = false }

            do {
                try await subscriptionManager.purchase(product)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                showError = true
            }
        }
    }

    private func restorePurchases() async {
        isPurchasing = true
        defer { isPurchasing = false }

        do {
            try await subscriptionManager.restorePurchases()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    #if DEBUG && targetEnvironment(simulator)
        private func handleMockPurchase() {
            guard let productID = selectedMockProductID else { return }

            Task {
                isPurchasing = true
                defer { isPurchasing = false }

                do {
                    try await subscriptionManager.purchaseMockProduct(withID: productID)
                    dismiss()
                } catch {
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
        }
    #endif
}

// MARK: - Header View

// PlusHeaderView and CurrentPlusStatusView are defined in Plus/PlusHeaderComponents.swift

// MARK: - Features List

struct PlusFeaturesListView: View {
    /// Only what Plus really unlocks (`.prd/01-spec.md` D5): the GitHub backup. Nothing else is gated.
    let features = [
        (NSLocalizedString("settings.vip.feature.github_sync", comment: ""),
         NSLocalizedString("settings.vip.feature.github_sync_desc", comment: ""),
         "icloud.and.arrow.up"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(NSLocalizedString("settings.vip.features_title", comment: ""))
                .font(.headline)

            ForEach(features, id: \.0) { feature in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: feature.2)
                        .font(.system(size: 24))
                        .foregroundColor(.purple)
                        .frame(width: 32)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(feature.0)
                            .font(.subheadline)
                            .fontWeight(.medium)

                        Text(feature.1)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Spacer()
                }
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.systemGray6))
        )
    }
}

// MARK: - Components

// PlusPricingSection, PricingCard, and PlusActionButton are defined in Plus/PlusPricingComponents.swift

// MARK: - Terms View

struct PlusTermsView: View {
    var body: some View {
        VStack(spacing: 8) {
            Text(NSLocalizedString("settings.vip.subscription_terms", comment: ""))
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 16) {
                Button(NSLocalizedString("settings.vip.terms_of_service", comment: "")) {
                    // Future Enhancement: Open terms URL
                }

                Button(NSLocalizedString("settings.vip.privacy_policy", comment: "")) {
                    // Future Enhancement: Open privacy URL
                }
            }
            .font(.caption)
        }
        .padding(.top)
    }
}

// MARK: - Mock Components for Simulator

// MockPlusPricingSection, MockPricingCard, and MockPlusActionButton are defined in Plus/PlusPricingComponents.swift

#Preview {
    PlusSubscriptionView()
}
