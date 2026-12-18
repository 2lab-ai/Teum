//
//  AppIntent.swift
//  Widget
//

import AppIntents
import TeumWidgetSupport
import TeumCore
import Foundation
import WidgetKit

// Define the entity for DDay
struct DDayEntity: AppEntity {
    var id: UUID
    var title: String
    var date: Date

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(stringLiteral: "D-day")
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: LocalizedStringResource(stringLiteral: title))
    }

    static var defaultQuery = DDayEntityQuery()
}

// Define the entity query
struct DDayEntityQuery: EntityQuery {
    func entities(for identifiers: [DDayEntity.ID]) async throws -> [DDayEntity] {
        let ddays = WidgetData.ddays()
        return ddays.filter { identifiers.contains($0.id) }
            .map { DDayEntity(id: $0.id, title: $0.title, date: $0.date) }
    }

    func suggestedEntities() async throws -> [DDayEntity] {
        let ddays = WidgetData.ddays()
        return ddays.map { DDayEntity(id: $0.id, title: $0.title, date: $0.date) }
    }
}
