//
//  SubscriptionFeature.swift
//  Domain
//
//  Features that subscriptions can unlock.

import Foundation

public enum SubscriptionFeature: String, Codable, Sendable, Equatable {
    case githubSync
    case talkAlarmVoIP
    case brainGameQueens
    case threadsPosting
}
