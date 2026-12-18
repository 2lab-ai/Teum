//
//  InjectedNoteProvider.swift
//  App
//
//  NoteProvider implementation with dependency injection
//

import TeumCore
import Foundation

// Note provider that uses injected DayNoteManager
public struct InjectedNoteProvider: NoteProvider {
    private let dayNoteManager: DayNoteManager

    public init(dayNoteManager: DayNoteManager) {
        self.dayNoteManager = dayNoteManager
    }

    public func loadNotes() -> [DayNote] {
        dayNoteManager.loadNotes()
    }

    public func loadAllNotes() -> [DayNote] {
        dayNoteManager.loadAllNotes()
    }

    public func firstNoteDate(for date: Date) -> Date? {
        dayNoteManager.firstNoteDate(for: date)
    }
}
