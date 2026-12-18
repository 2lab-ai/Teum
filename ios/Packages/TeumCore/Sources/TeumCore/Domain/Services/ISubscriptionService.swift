//
//  ISubscriptionService.swift
//  Domain
//
//  L1 Domain Layer - Subscription Service Interface
//  This interface defines subscription checking without implementation details

import Foundation

/// Interface for checking subscription status
public protocol ISubscriptionService {
    /// Feature-based checks (preferred)
    func hasFeatureSync(_ feature: SubscriptionFeature) -> Bool
    func hasFeature(_ feature: SubscriptionFeature) async -> Bool
}
