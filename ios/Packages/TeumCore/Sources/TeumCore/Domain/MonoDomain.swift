// Domain - L1: Pure Business Logic Layer
// This layer contains pure domain models, business rules, and value objects
// No external dependencies, no framework-specific code

import Foundation

/// Marker protocol for domain entities
public protocol DomainEntity {
    associatedtype EntityID: Hashable
    var id: EntityID { get }
}

/// Marker protocol for domain value objects
public protocol ValueObject: Equatable {}

/// Marker protocol for domain repositories (ports)
public protocol Repository {
    associatedtype Entity: DomainEntity
}

/// Marker protocol for domain use cases
public protocol UseCase {
    associatedtype Input
    associatedtype Output

    func execute(_ input: Input) async throws -> Output
}
