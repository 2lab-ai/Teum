//
//  StreakManager.swift
//  App
//
//  The streak the screens show: TeumCore `Streak`, recomputed from the notes whenever they change.
//  Nothing is stored — a streak can't drift from the notes it counts.
//

#if !EXTENSION
    import TeumCore
    import Foundation
    import SwiftUI
    import WidgetKit

    @MainActor
    public final class StreakManager: ObservableObject {
        @Published public private(set) var streak: Streak

        private let noteProvider: NoteProvider
        private let grid: () -> TimeGrid
        private let now: () -> Date

        public var currentStreak: Int { streak.currentStreak }
        public var longestStreak: Int { streak.longestStreak }

        /// - Parameters:
        ///   - grid: the day grid (defaults to this device's time zone and the user's week start)
        ///   - now: the clock (tests pass a fixed date)
        public init(
            noteProvider: NoteProvider,
            grid: @escaping () -> TimeGrid = { .onThisDevice },
            now: @escaping () -> Date = Date.init
        ) {
            self.noteProvider = noteProvider
            self.grid = grid
            self.now = now
            streak = Streak(notes: noteProvider.loadNotes(), today: now(), grid: grid())
            NotificationCenter.default.addObserver(
                self, selector: #selector(notesChanged), name: .dayNoteDataChanged, object: nil
            )
        }

        /// A day with at least one visible note.
        public func hasActivity(for date: Date) -> Bool {
            streak.activeDays.contains(grid().day(of: date))
        }

        /// Recompute from the current notes; widgets reload only when the streak changed.
        public func refresh() {
            let updated = Streak(notes: noteProvider.loadNotes(), today: now(), grid: grid())
            guard updated != streak else { return }
            streak = updated
            WidgetCenter.shared.reloadAllTimelines()
        }

        @objc private func notesChanged() {
            refresh()
        }
    }
#endif // !EXTENSION
