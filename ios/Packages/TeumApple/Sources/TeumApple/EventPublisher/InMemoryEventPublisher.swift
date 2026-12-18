//
//  InMemoryEventPublisher.swift
//  TeumApple
//
//  In-process implementation of IEventPublisher
//

import Combine
import TeumCore
import Foundation

public class InMemoryEventPublisher: IEventPublisher {
    private let eventSubject = PassthroughSubject<DomainEvent, Never>()
    private var handlers: [UUID: (DomainEvent) async -> Void] = [:]
    private var cancellables = Set<AnyCancellable>()

    public init() {
        // Forward events to all handlers
        eventSubject.sink { [weak self] event in
            guard let self else { return }
            Task {
                for handler in self.handlers.values {
                    await handler(event)
                }
            }
        }
        .store(in: &cancellables)
    }

    public func publish(_ event: DomainEvent) async {
        eventSubject.send(event)
    }

    public func subscribe(_ handler: @escaping (DomainEvent) async -> Void) -> UUID {
        let id = UUID()
        handlers[id] = handler
        return id
    }

    public func unsubscribe(_ subscriptionId: UUID) {
        handlers.removeValue(forKey: subscriptionId)
    }
}
