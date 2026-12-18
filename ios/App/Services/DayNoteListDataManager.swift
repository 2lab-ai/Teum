import TeumApple
import TeumCore
import SwiftUI
#if !EXTENSION
#endif

/// Manages data fetching and processing for DayNoteListView
@MainActor
class DayNoteListDataManager: ObservableObject {
    @Published var deletedNote: DayNote?
    @Published var showDeleteToast = false

    private var deleteTimer: Timer?

    /// Get valid notes filtered and sorted
    func getValidNotes(from manager: DayNoteManager) -> [DayNote] {
        manager.notes
            .filter(\.isVisible)
            .sorted { firstNote, secondNote in firstNote.date > secondNote.date }
    }

    /// Get grouped posts from valid notes
    func getGroupedPosts(from notes: [DayNote]) -> [PostGroup] {
        PostGrouper.groupPosts(notes)
    }

    /// Delete note with undo capability
    func deleteNoteWithUndo(_ note: DayNote, manager: DayNoteManager) {
        // Cancel any existing delete timer
        deleteTimer?.invalidate()

        // Store the note for undo
        deletedNote = note
        showDeleteToast = true

        // Delete the note
        manager.deleteNote(note)

        // Set a timer to clear the deleted note after 10 seconds
        deleteTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.deletedNote = nil
                self?.showDeleteToast = false
            }
        }
    }

    /// Undo the last delete operation
    func undoDelete(manager: DayNoteManager) {
        guard let note = deletedNote else { return }

        // Cancel the timer
        deleteTimer?.invalidate()
        deleteTimer = nil

        // Restore the note
        manager.saveNote(note)

        // Clear the deleted note and hide toast
        deletedNote = nil
        showDeleteToast = false
    }

    /// Check if date header should be shown for a group
    func shouldShowDateHeaderForGroup(
        _ group: PostGroup,
        at index: Int,
        in groups: [PostGroup]
    ) -> Bool {
        guard let firstPost = group.posts.first else { return false }

        // Always show header for the first group
        if index == 0 { return true }

        // Show header if the previous group's last post is on a different day
        if index > 0,
           let previousGroup = groups[safe: index - 1],
           let previousLastPost = previousGroup.posts.last
        {
            return !Calendar.current.isDate(
                previousLastPost.date,
                inSameDayAs: firstPost.date
            )
        }

        return false
    }

    /// Check if day separator should be shown for a group
    func shouldShowDaySeparatorForGroup(
        _ group: PostGroup,
        at index: Int,
        in groups: [PostGroup]
    ) -> Bool {
        guard let lastPost = group.posts.last else { return false }

        // Never show separator for the last group
        if index == groups.count - 1 { return false }

        // Show separator if the next group's first post is on a different day
        if index < groups.count - 1,
           let nextGroup = groups[safe: index + 1],
           let nextFirstPost = nextGroup.posts.first
        {
            return !Calendar.current.isDate(
                lastPost.date,
                inSameDayAs: nextFirstPost.date
            )
        }

        return false
    }

    deinit {
        deleteTimer?.invalidate()
    }
}
