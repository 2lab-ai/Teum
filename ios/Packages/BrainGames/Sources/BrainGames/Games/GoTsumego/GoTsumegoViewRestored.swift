import TeumCore
import SwiftUI

/// Helper to construct a Tsumego view from a persisted snapshot
public struct GoTsumegoViewRestored: View {
    private let snapshot: GoTsumegoGame.Snapshot
    private let difficulty: MiniGame.Difficulty
    private let onComplete: () -> Void

    public init(snapshot: GoTsumegoGame.Snapshot, difficulty: MiniGame.Difficulty, onComplete: @escaping () -> Void) {
        self.snapshot = snapshot
        self.difficulty = difficulty
        self.onComplete = onComplete
    }

    public var body: some View {
        GoTsumegoViewRestoredInner(snapshot: snapshot, difficulty: difficulty, onComplete: onComplete)
    }
}

private struct GoTsumegoViewRestoredInner: View {
    @StateObject private var vm: GoTsumegoViewModel
    private let onComplete: () -> Void

    init(snapshot: GoTsumegoGame.Snapshot, difficulty: MiniGame.Difficulty, onComplete: @escaping () -> Void) {
        _vm = StateObject(wrappedValue: GoTsumegoViewModel(restored: snapshot, difficulty: difficulty, onComplete: { _ in onComplete() }))
        self.onComplete = onComplete
    }

    var body: some View { GoTsumegoView(viewModel: vm, isPreview: false, isChallenge: true, onDismiss: {}) }
}
