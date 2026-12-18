//
//  PlusPricingComponents.swift
//  App
//
//  Plus Pricing display components

import TeumApple
import StoreKit
import SwiftUI

// MARK: - Pricing Section

struct PlusPricingSection: View {
    let products: [Product]
    @Binding var selectedProduct: Product?

    var sortedProducts: [Product] {
        products.sorted { product1, product2 in
            // Order: Annual (most popular), Monthly, Lifetime
            if product1.id.contains("annual") { return true }
            if product2.id.contains("annual") { return false }
            if product1.id.contains("monthly") { return true }
            if product2.id.contains("monthly") { return false }
            return false
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(NSLocalizedString("settings.vip.choose_plan", comment: ""))
                .font(.headline)

            ForEach(sortedProducts, id: \.id) { product in
                PricingCard(
                    product: product,
                    isSelected: selectedProduct?.id == product.id,
                    badge: badge(for: product),
                    highlight: product.id.contains("annual")
                ) {
                    selectedProduct = product
                }
            }
        }
    }

    private func badge(for product: Product) -> String? {
        if product.id.contains("annual") {
            return annualSavingsPercent.map { String(format: NSLocalizedString("settings.vip.save_percent", comment: ""), $0) }
        } else if product.id.contains("lifetime") {
            return NSLocalizedString("settings.vip.best_value", comment: "")
        }
        return nil
    }

    /// How much the annual plan saves against twelve monthly payments, from the store's real prices.
    private var annualSavingsPercent: Int? {
        guard let annual = products.first(where: { $0.id.contains("annual") }),
              let monthly = products.first(where: { $0.id.contains("monthly") }),
              monthly.price > 0
        else { return nil }
        let ratio = NSDecimalNumber(decimal: annual.price / (monthly.price * 12)).doubleValue
        let percent = Int(((1 - ratio) * 100).rounded(.down))
        return percent > 0 ? percent : nil
    }
}

// MARK: - Pricing Card

struct PricingCard: View {
    let product: Product
    let isSelected: Bool
    var badge: String?
    var highlight: Bool = false
    let onTap: () -> Void

    private var planName: String {
        if product.id.contains("monthly") {
            return NSLocalizedString("settings.vip.plan.monthly", comment: "")
        } else if product.id.contains("annual") {
            return NSLocalizedString("settings.vip.plan.annual", comment: "")
        } else if product.id.contains("lifetime") {
            return NSLocalizedString("settings.vip.plan.lifetime", comment: "")
        }
        return product.displayName
    }

    private var planDescription: String {
        if product.id.contains("monthly") {
            return NSLocalizedString("settings.vip.billed_monthly", comment: "")
        } else if product.id.contains("annual") {
            return NSLocalizedString("settings.vip.billed_yearly", comment: "")
        } else if product.id.contains("lifetime") {
            return NSLocalizedString("settings.vip.onetime_purchase", comment: "")
        }
        return ""
    }

    /// "3일 무료 체험" when the store offers this user a free trial; nil otherwise.
    @State private var freeTrial: String?

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(planName)
                            .font(.headline)

                        Text(planDescription)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 4) {
                        Text(product.displayPrice)
                            .font(.title2)
                            .fontWeight(.bold)

                        if let monthlyPrice = calculateMonthlyPrice(for: product) {
                            Text(monthlyPrice)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                if let freeTrial {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                            .font(.caption)

                        Text(freeTrial)
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                }

                if let badge {
                    Text(badge)
                        .font(.caption)
                        .fontWeight(.bold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(highlight ? Color.purple : Color.blue)
                        )
                        .foregroundColor(.white)
                }
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? Color.purple.opacity(0.1) : Color(.systemGray6))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(
                        isSelected ? Color.purple : Color.clear,
                        lineWidth: 2
                    )
            )
        }
        .buttonStyle(.plain)
        .task(id: product.id) { freeTrial = await product.freeTrialText() }
    }

    private func calculateMonthlyPrice(for product: Product) -> String? {
        if product.id.contains("annual") {
            // Calculate monthly price for annual plan
            let monthlyAmount = product.price / 12
            let formatter = NumberFormatter()
            formatter.numberStyle = .currency
            formatter.currencyCode = product.priceFormatStyle.currencyCode
            if let formatted = formatter.string(from: NSNumber(value: Double(truncating: monthlyAmount as NSNumber))) {
                return String(format: NSLocalizedString("settings.vip.per_month", comment: ""), formatted)
            }
        }
        return nil
    }
}

// MARK: - Action Button

struct PlusActionButton: View {
    let selectedProduct: Product?
    @Binding var isPurchasing: Bool
    let onPurchase: () -> Void
    @State private var offersFreeTrial = false

    var body: some View {
        Button(action: onPurchase) {
            HStack {
                if isPurchasing {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle())
                        .scaleEffect(0.8)
                } else {
                    Text(buttonTitle)
                        .fontWeight(.semibold)
                }
            }
            .frame(maxWidth: .infinity)
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(selectedProduct != nil ? Color.purple : Color.gray)
            )
            .foregroundColor(.white)
        }
        .disabled(selectedProduct == nil || isPurchasing)
        .task(id: selectedProduct?.id) { offersFreeTrial = await selectedProduct?.freeTrialText() != nil }
    }

    private var buttonTitle: String {
        guard let product = selectedProduct else {
            return NSLocalizedString("settings.vip.select_plan", comment: "")
        }

        if product.id.contains("lifetime") {
            return NSLocalizedString("settings.vip.get_lifetime", comment: "")
        } else if offersFreeTrial {
            return NSLocalizedString("settings.vip.start_trial", comment: "")
        }

        return NSLocalizedString("settings.vip.subscribe", comment: "")
    }
}

extension Product {
    /// "3일 무료 체험" from the subscription's introductory offer, when it is a free trial and this
    /// user can still take it. nil for everything else — the paywall never states a trial the
    /// store will not give.
    func freeTrialText() async -> String? {
        guard let subscription, let offer = subscription.introductoryOffer, offer.paymentMode == .freeTrial,
              await subscription.isEligibleForIntroOffer
        else { return nil }
        var components = DateComponents()
        switch offer.period.unit {
        case .day: components.day = offer.period.value
        case .week: components.weekOfMonth = offer.period.value
        case .month: components.month = offer.period.value
        case .year: components.year = offer.period.value
        @unknown default: return nil
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = LanguageService.shared.locale
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.calendar = calendar
        guard let period = formatter.string(from: components) else { return nil }
        return String(format: NSLocalizedString("settings.vip.free_trial_format", comment: ""), period)
    }
}

// MARK: - Mock Components for Debug

#if DEBUG && targetEnvironment(simulator)
    struct MockPlusPricingSection: View {
        @Binding var selectedProductID: String?

        let mockProducts = [
            ("mono.vip.annual", "Annual", "$99.99/year", "SAVE 17%", true),
            ("mono.vip.monthly", "Monthly", "$9.99/month", nil, false),
            ("mono.vip.lifetime", "Lifetime", "$299.99", "BEST VALUE", false),
        ]

        var body: some View {
            VStack(spacing: 16) {
                Text(NSLocalizedString("settings.vip.choose_plan", comment: ""))
                    .font(.headline)

                ForEach(mockProducts, id: \.0) { product in
                    MockPricingCard(
                        productID: product.0,
                        planName: product.1,
                        price: product.2,
                        badge: product.3,
                        highlight: product.4,
                        isSelected: selectedProductID == product.0
                    ) {
                        selectedProductID = product.0
                    }
                }
            }
        }
    }

    struct MockPricingCard: View {
        let productID: String
        let planName: String
        let price: String
        let badge: String?
        let highlight: Bool
        let isSelected: Bool
        let onTap: () -> Void

        var body: some View {
            Button(action: onTap) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(planName)
                                .font(.headline)

                            Text(planDescription)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        Spacer()

                        Text(price)
                            .font(.title2)
                            .fontWeight(.bold)
                    }

                    if let badge {
                        Text(badge)
                            .font(.caption)
                            .fontWeight(.bold)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                Capsule()
                                    .fill(highlight ? Color.purple : Color.blue)
                            )
                            .foregroundColor(.white)
                    }
                }
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(isSelected ? Color.purple.opacity(0.1) : Color(.systemGray6))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(
                            isSelected ? Color.purple : Color.clear,
                            lineWidth: 2
                        )
                )
            }
            .buttonStyle(.plain)
        }

        private var planDescription: String {
            if productID.contains("monthly") {
                return NSLocalizedString("settings.vip.billed_monthly", comment: "")
            } else if productID.contains("annual") {
                return NSLocalizedString("settings.vip.billed_yearly", comment: "")
            } else if productID.contains("lifetime") {
                return NSLocalizedString("settings.vip.onetime_purchase", comment: "")
            }
            return ""
        }
    }

    struct MockPlusActionButton: View {
        let selectedProductID: String?
        @Binding var isPurchasing: Bool
        let onPurchase: () -> Void

        var body: some View {
            Button(action: onPurchase) {
                HStack {
                    if isPurchasing {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle())
                            .scaleEffect(0.8)
                    } else {
                        Text(buttonTitle)
                            .fontWeight(.semibold)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(selectedProductID != nil ? Color.purple : Color.gray)
                )
                .foregroundColor(.white)
            }
            .disabled(selectedProductID == nil || isPurchasing)
        }

        private var buttonTitle: String {
            guard let productID = selectedProductID else {
                return NSLocalizedString("settings.vip.select_plan", comment: "")
            }

            if productID.contains("lifetime") {
                return NSLocalizedString("settings.vip.get_lifetime_mock", comment: "")
            } else {
                return NSLocalizedString("settings.vip.start_trial_mock", comment: "")
            }
        }
    }
#endif
