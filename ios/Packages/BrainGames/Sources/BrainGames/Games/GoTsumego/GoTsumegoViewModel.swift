import TeumCore
import Foundation
import SwiftUI

@MainActor
final class GoTsumegoViewModel: ObservableObject {
    @Published var game: GoTsumegoGame
    @Published var hintPos: GoPos?
    @Published var showingHint = false
    @Published var infoMessage: String = ""

    private let onComplete: ((Int) -> Void)?

    init(difficulty: MiniGame.Difficulty, onComplete: ((Int) -> Void)? = nil) {
        self.onComplete = onComplete
        game = GoTsumegoGame(difficulty: difficulty.asTsumego)
    }

    convenience init(restored snapshot: GoTsumegoGame.Snapshot, difficulty: MiniGame.Difficulty, onComplete: ((Int) -> Void)? = nil) {
        self.init(difficulty: difficulty, onComplete: onComplete)
        game.restore(from: snapshot)
    }

    func start() {}

    func tap(row: Int, col: Int) {
        game.handleTap(row: row, col: col)
        if let msg = game.errorMessage { infoMessage = msg } else { infoMessage = "" }
        // Only a living group solves the problem; a lost game waits for "reset".
        if game.isComplete, game.didPlayerSurvive { onComplete?(calculateScore()) }
        showingHint = false; hintPos = nil
    }

    func requestHint() {
        // Prefer smart (MCTS) hint; fallback to heuristic
        let pos = game.requestSmartHint() ?? game.requestHint()
        if let pos {
            hintPos = pos
            showingHint = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                showingHint = false
            }
        }
    }

    func undo() { game.undo(); showingHint = false; hintPos = nil; infoMessage = "" }
    func reset() { game.reset(); showingHint = false; hintPos = nil; infoMessage = "" }

    func calculateScore() -> Int {
        let base = game.didPlayerSurvive ? 1000 : 0
        return base + game.hintsAvailable * 100
    }
}
