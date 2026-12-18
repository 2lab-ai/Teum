//
//  DomainEvent.swift
//  Domain
//
//  L1 Domain Layer - Domain Events
//  These events represent important occurrences in the domain

import Foundation

/// Domain event types
public enum DomainEvent {
    case noteCreated(DayNote)
    case noteUpdated(DayNote)
    case noteDeleted(UUID)
    case streakMilestoneReached(days: Int)
    case memoryFound(note: DayNote, yearsAgo: Int)
    // Media events
    case mediaAdded(noteId: UUID, mediaId: UUID)
    case mediaUpdated(noteId: UUID, mediaId: UUID)
    case mediaDeleted(noteId: UUID, mediaId: UUID)
    case mediaReordered(noteId: UUID)
}
