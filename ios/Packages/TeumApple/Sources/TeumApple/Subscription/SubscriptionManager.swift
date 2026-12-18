// swiftlint:disable file_length
import Combine
import TeumCore
import Foundation
import os.log
import StoreKit

@MainActor
public final class SubscriptionManager: ObservableObject {
    public static let shared = SubscriptionManager()

    // Product IDs are centralized in StoreProducts

    // Keys (zero-compat: renamed; no fallback)
    private let plusStatusKey = "plus.status"

    @Published public private(set) var plusStatus: PlusStatus = .none
    @Published public private(set) var isLoadingProducts = false
    @Published public private(set) var products: [Product] = []
    @Published public private(set) var purchasedSubscriptions: [Product] = []
    @Published public private(set) var purchaseError: PurchaseError?

    private var updateListenerTask: Task<Void, Never>?
    private let userDefaults: UserDefaults

    public enum PlusStatus: Equatable, Codable {
        case none
        case trial(daysLeft: Int)
        case monthly
        case annual
        case lifetime

        public var hasAccess: Bool {
            self != .none
        }

        public var displayName: String {
            switch self {
            case .none: "Free"
            case let .trial(days): "Trial (\(days) days left)"
            case .monthly: "Monthly"
            case .annual: "Annual"
            case .lifetime: "Lifetime"
            }
        }

        public var isSubscription: Bool {
            switch self {
            case .monthly, .annual, .trial: true
            case .none, .lifetime: false
            }
        }
    }

    private init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults

        // Load saved Plus status
        loadPlusStatus()

        #if DEBUG && targetEnvironment(simulator)
            // Initialize mock purchase status
            updateMockPurchaseStatus()
        #else
            // Start listening for transaction updates
            updateListenerTask = listenForTransactions()
        #endif

        // Load products and check status
        Task {
            await loadProducts()
            #if !DEBUG || !targetEnvironment(simulator)
                await updatePurchasedProducts()
            #endif
        }

        // Listen for Plus status changes from test menu
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePlusStatusChanged),
            name: .plusStatusChanged,
            object: nil
        )
    }

    deinit {
        updateListenerTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Public Methods

    public func loadProducts() async {
        isLoadingProducts = true
        defer { isLoadingProducts = false }

        #if DEBUG && targetEnvironment(simulator)
            // Load mock products for simulator testing
            loadMockProducts()
        #else
            do {
                let products = try await Product.products(for: [
                    StoreProducts.plusMonthly,
                    StoreProducts.plusAnnual,
                    StoreProducts.lifetimeFounder,
                ])

                self.products = products.sorted { $0.price < $1.price }
            } catch {
                os_log(.error, "Failed to load products: %{public}@", error.localizedDescription)
            }
        #endif
    }

    public func purchase(_ product: Product) async throws {
        // Check if already has access
        if plusStatus.hasAccess, plusStatus != .trial(daysLeft: 0) {
            throw PurchaseError.alreadyPurchased
        }

        let result = try await product.purchase()

        switch result {
        case let .success(verification):
            let transaction = try checkVerified(verification)
            await transaction.finish()
            await updatePurchasedProducts()

        case .userCancelled: throw PurchaseError.userCancelled

        case .pending: throw PurchaseError.purchasePending

        @unknown default: throw PurchaseError.unknown
        }
    }

    public func restorePurchases() async throws {
        var hasRestoredPurchase = false

        for await result in Transaction.currentEntitlements {
            do {
                let transaction = try checkVerified(result)

                if [StoreProducts.plusMonthly, StoreProducts.plusAnnual, StoreProducts.lifetimeFounder].contains(transaction.productID) {
                    hasRestoredPurchase = true
                    await transaction.finish()
                }
            } catch {
                os_log(.error, "Transaction verification failed: %{public}@", error.localizedDescription)
            }
        }

        if hasRestoredPurchase {
            await updatePurchasedProducts()
        } else {
            throw PurchaseError.nothingToRestore
        }
    }

    // MARK: - Private Methods

    // Removed legacy migration path per zero‑compat policy

    private func listenForTransactions() -> Task<Void, Never> {
        Task.detached { @MainActor in
            for await result in Transaction.updates {
                do {
                    let transaction = try self.checkVerified(result)

                    if [StoreProducts.plusMonthly, StoreProducts.plusAnnual, StoreProducts.lifetimeFounder].contains(transaction.productID) {
                        await transaction.finish()
                        await self.updatePurchasedProducts()
                    }
                } catch {
                    os_log(.error, "Transaction verification failed: %{public}@", error.localizedDescription)
                }
            }
        }
    }

    private func updatePurchasedProducts() async {
        var purchasedProducts: [Product] = []
        var newStatus: PlusStatus = .none

        // Check for lifetime purchase
        for await result in Transaction.currentEntitlements {
            do {
                let transaction = try checkVerified(result)

                // Handle lifetime
                if transaction.productID == StoreProducts.lifetimeFounder {
                    newStatus = .lifetime
                    if let product = products.first(where: { $0.id == StoreProducts.lifetimeFounder }) {
                        purchasedProducts.append(product)
                    }
                    break
                }

                // Handle subscriptions
                if transaction.productID == StoreProducts.plusMonthly || transaction.productID == StoreProducts.plusAnnual {
                    if let product = products.first(where: { $0.id == transaction.productID }) {
                        purchasedProducts.append(product)
                    }

                    // Access lasts until the store's expiration date. A trial is the period the store
                    // granted with the introductory offer — not a guessed number of days.
                    if let expirationDate = transaction.expirationDate, expirationDate > Date() {
                        if transaction.offerType == .introductory {
                            let daysLeft = Calendar(identifier: .gregorian)
                                .dateComponents([.day], from: Date(), to: expirationDate).day ?? 0
                            newStatus = .trial(daysLeft: max(0, daysLeft))
                        } else {
                            newStatus = transaction.productID == StoreProducts.plusMonthly ? .monthly : .annual
                        }
                    }
                }
            } catch {
                os_log(.error, "Failed to check transaction: %{public}@", error.localizedDescription)
            }
        }

        purchasedSubscriptions = purchasedProducts

        plusStatus = newStatus
        savePlusStatus()
    }

    private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified: throw PurchaseError.verificationFailed
        case let .verified(safe):
            return safe
        }
    }

    private func savePlusStatus() {
        if let encoded = try? JSONEncoder().encode(plusStatus) {
            userDefaults.set(encoded, forKey: plusStatusKey)
        }
    }

    private func loadPlusStatus() {
        if let data = userDefaults.data(forKey: plusStatusKey),
           let status = try? JSONDecoder().decode(PlusStatus.self, from: data)
        {
            plusStatus = status
        } else {
            plusStatus = .none
        }
    }

    @objc private func handlePlusStatusChanged() {
        let hasPlus = userDefaults.data(forKey: plusStatusKey) != nil

        if !hasPlus {
            // Plus has been explicitly disabled (likely from test menu)
            plusStatus = .none
        } else {
            // Reload Plus status from UserDefaults
            loadPlusStatus()
        }

        // Don't post notification here to avoid infinite loop
        // The UI will update automatically via @Published property
    }

    // MARK: - Accessors

    // Plan-level accessors removed. Use feature checks below.

    // MARK: - Feature Checks

    /// Async feature check on main actor
    public func hasFeature(_ feature: SubscriptionFeature) -> Bool {
        switch feature {
        case .githubSync:
            plusStatus.hasAccess
        case .brainGameQueens:
            plusStatus.hasAccess
        case .talkAlarmVoIP:
            // Lifetime Founder unlocks VoIP until next version
            plusStatus == .lifetime
        case .threadsPosting:
            plusStatus == .lifetime
        }
    }

    /// Synchronous feature check (reads persisted status)
    public nonisolated func hasFeatureSync(_ feature: SubscriptionFeature) -> Bool {
        guard let data = UserDefaults.standard.data(forKey: "plus.status"),
              let status = try? JSONDecoder().decode(PlusStatus.self, from: data)
        else { return false }

        switch feature {
        case .githubSync:
            return status.hasAccess
        case .brainGameQueens:
            return status.hasAccess
        case .talkAlarmVoIP:
            return status == .lifetime
        case .threadsPosting:
            return status == .lifetime
        }
    }
}

// MARK: - Notifications

public extension Notification.Name {
    static let plusStatusChanged = Notification.Name("PlusStatusChanged")
}

// MARK: - Mock Products for Simulator

#if DEBUG && targetEnvironment(simulator)
    /// Mock product for simulator testing
    public struct MockProduct: Identifiable {
        public let id: String
        public let displayName: String
        public let displayPrice: String
        public let price: Decimal

        /// Convert mock product to appear like a real Product
        var asProduct: Product? {
            nil // Products can't be created manually, this is just for type compatibility
        }
    }

    extension SubscriptionManager {
        // Mock purchase state keys
        private static let mockPurchasedProductsKey = "mock.purchased.products"
        private static let mockPurchaseDateKey = "mock.purchase.date"

        /// Create mock products for simulator testing
        private func loadMockProducts() {
            // Create mock products that mirror real ones
            let mockMonthly = MockProduct(
                id: StoreProducts.plusMonthly,
                displayName: "Plus Monthly",
                displayPrice: "$3.00",
                price: 3.00
            )

            let mockAnnual = MockProduct(
                id: StoreProducts.plusAnnual,
                displayName: "Plus Annual",
                displayPrice: "$30.00",
                price: 30.00
            )

            let mockLifetime = MockProduct(
                id: StoreProducts.lifetimeFounder,
                displayName: "Lifetime Founder",
                displayPrice: "$99.00",
                price: 99.00
            )

            // Store mock products (we'll handle these specially in the UI)
            userDefaults.set([mockMonthly.id, mockAnnual.id, mockLifetime.id], forKey: "mock.available.products")

            // Update mock purchase status
            updateMockPurchaseStatus()
        }

        /// Purchase a mock product
        public func purchaseMockProduct(withID productID: String) async throws {
            guard [StoreProducts.plusMonthly, StoreProducts.plusAnnual, StoreProducts.lifetimeFounder].contains(productID) else {
                throw PurchaseError.productNotFound
            }

            // Simulate purchase delay
            try await Task.sleep(nanoseconds: 1_000_000_000) // 1 second

            // Save mock purchase
            var purchasedProducts = userDefaults.stringArray(forKey: Self.mockPurchasedProductsKey) ?? []
            if !purchasedProducts.contains(productID) {
                purchasedProducts.append(productID)
            }
            userDefaults.set(purchasedProducts, forKey: Self.mockPurchasedProductsKey)
            userDefaults.set(Date(), forKey: Self.mockPurchaseDateKey)

            // Update status
            updateMockPurchaseStatus()
        }

        /// Update Plus status based on mock purchases
        private func updateMockPurchaseStatus() {
            // Always enable lifetime Plus in simulator for testing purposes
            plusStatus = .lifetime

            // Original implementation (commented out for simulator testing):
            // let purchasedProducts = userDefaults.stringArray(forKey: Self.mockPurchasedProductsKey) ?? []
            //
            // if purchasedProducts.contains(Self.lifetimeID) {
            //     vipStatus = .lifetime
            // } else if purchasedProducts.contains(Self.annualID) {
            //     vipStatus = .annual
            // } else if purchasedProducts.contains(Self.monthlyID) {
            //     // Check if in trial period (7 days)
            //     if let purchaseDate = userDefaults.object(forKey: Self.mockPurchaseDateKey) as? Date {
            //         let daysSincePurchase = Calendar.current.dateComponents([.day], from: purchaseDate, to: Date()).day ?? 0
            //         if daysSincePurchase < 7 {
            //             vipStatus = .trial(daysLeft: max(0, 7 - daysSincePurchase))
            //         } else {
            //             vipStatus = .monthly
            //         }
            //     } else {
            //         vipStatus = .monthly
            //     }
            // } else {
            //     vipStatus = .none
            // }

            savePlusStatus()
        }

        /// Reset all mock purchases (for testing)
        public func resetMockPurchases() {
            userDefaults.removeObject(forKey: Self.mockPurchasedProductsKey)
            userDefaults.removeObject(forKey: Self.mockPurchaseDateKey)
            plusStatus = .none
            savePlusStatus()
        }

        /// Get mock products for display
        public func getMockProducts() -> [MockProduct] {
            [
                MockProduct(
                    id: StoreProducts.plusMonthly,
                    displayName: "Plus Monthly",
                    displayPrice: "$3.00",
                    price: 3.00
                ),
                MockProduct(
                    id: StoreProducts.plusAnnual,
                    displayName: "Plus Annual",
                    displayPrice: "$30.00",
                    price: 30.00
                ),
                MockProduct(
                    id: StoreProducts.lifetimeFounder,
                    displayName: "Lifetime Founder",
                    displayPrice: "$99.00",
                    price: 99.00
                ),
            ]
        }
    }
#endif

// MARK: - Purchase Error

public enum PurchaseError: LocalizedError {
    case productNotFound
    case alreadyPurchased
    case userCancelled
    case purchasePending
    case verificationFailed
    case nothingToRestore
    case unknown

    public var errorDescription: String? {
        switch self {
        case .productNotFound:
            "Product not found in the App Store"
        case .alreadyPurchased:
            "Plus access has already been purchased"
        case .userCancelled:
            "Purchase was cancelled"
        case .purchasePending:
            "Purchase is pending approval"
        case .verificationFailed:
            "Purchase verification failed"
        case .nothingToRestore:
            "No purchases to restore"
        case .unknown:
            "An unknown error occurred"
        }
    }
}
