//
//  GitHubID.swift
//  Domain
//
//  Migrated from CoreLogic
//

import Foundation

public struct GitHubID: Identifiable, Codable, Equatable {
    public let id: UUID
    public var username: String
    public var displayName: String
    public var isDefault: Bool

    public init(
        id: UUID = UUID(),
        username: String,
        displayName: String,
        isDefault: Bool = false
    ) {
        self.id = id
        self.username = username
        self.displayName = displayName
        self.isDefault = isDefault
    }
}
