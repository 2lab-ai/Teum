//
//  IEventPublisher.swift
//  Domain
//
//  L1 Domain Layer - Event Publishing Interface
//  This interface defines how domain events are published

import Foundation

/// Interface for publishing domain events
public protocol IEventPublisher {
    /// Publish a domain event
    func publish(_ event: DomainEvent) async

    /// Subscribe to domain events
    func subscribe(_ handler: @escaping (DomainEvent) async -> Void) -> UUID

    /// Unsubscribe from domain events
    func unsubscribe(_ subscriptionId: UUID)
}
