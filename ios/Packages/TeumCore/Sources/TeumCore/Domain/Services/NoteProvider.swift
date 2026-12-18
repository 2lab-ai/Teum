//
//  NoteProvider.swift
//  App
//
//  Protocol to decouple StreakManager from DayNoteManager
//

import Foundation

@MainActor
public protocol NoteProvider {
    func loadNotes() -> [DayNote]
    func loadAllNotes() -> [DayNote]
    func firstNoteDate(for date: Date) -> Date?
}
