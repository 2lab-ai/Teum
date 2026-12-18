//
//  SubscriptionManagerAdapter.swift
//  App
//
//  Adapter to implement ISubscriptionService interface for SubscriptionManager

import TeumApple
import TeumCore
import Foundation

@MainActor
class SubscriptionManagerAdapter: ISubscriptionService {
    nonisolated func hasFeatureSync(_ feature: SubscriptionFeature) -> Bool {
        MainActor.assumeIsolated {
            SubscriptionManager.shared.hasFeatureSync(feature)
        }
    }

    nonisolated func hasFeature(_ feature: SubscriptionFeature) async -> Bool {
        await MainActor.run {
            SubscriptionManager.shared.hasFeature(feature)
        }
    }
}
