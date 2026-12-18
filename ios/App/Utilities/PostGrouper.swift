import TeumCore
import TeumApple
import Foundation

// MARK: - Post Grouping Models and Utilities

/// Represents a group of posts for display
struct PostGroup: Identifiable {
    let id: UUID
    let posts: [DayNote]
    let isCompact: Bool

    var totalCharCount: Int {
        posts.reduce(0) { accumulator, post in accumulator + post.charCount }
    }
}

/// Utility for grouping posts based on various criteria
enum PostGrouper {
    static func groupPosts(_ posts: [DayNote]) -> [PostGroup] {
        let groups = SharedSettings.compactGroupEnabled
            ? NoteListRules.groups(
                posts,
                grid: .onThisDevice,
                maxCharacters: SharedSettings.compactGroupCharLimit,
                maxGap: TimeInterval(SharedSettings.compactGroupTimeGap) * 60
            )
            : posts.map { [$0] }
        return groups.map { PostGroup(id: UUID(), posts: $0, isCompact: $0.count > 1) }
    }
}
