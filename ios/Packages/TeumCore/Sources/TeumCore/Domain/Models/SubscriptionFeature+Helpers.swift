//
//  SubscriptionFeature+Helpers.swift
//  Domain
//
//  Convenience helpers for reading features from sync/backup models.

import Foundation

public extension MonoSyncData.AppData {
    func hasFeature(_ feature: SubscriptionFeature) -> Bool { features.contains(feature) }
}
