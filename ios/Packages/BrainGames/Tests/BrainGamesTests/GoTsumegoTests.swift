@testable import BrainGames
import Foundation
import TeumCore
import Testing

@Suite
@MainActor
struct GoTsumegoTests {
    @Test("Every Talk Alarm difficulty maps to a tsumego difficulty")
    func difficultyMapping() {
        #expect(MiniGame.Difficulty.easy.asTsumego == .easy)
        #expect(MiniGame.Difficulty.medium.asTsumego == .medium)
        #expect(MiniGame.Difficulty.hard.asTsumego == .hard)
    }

    @Test("A snapshot restores the same board")
    func snapshotRoundTrip() {
        for difficulty in MiniGame.Difficulty.allCases {
            let game = GoTsumegoGame(difficulty: difficulty.asTsumego)
            let snapshot = game.snapshot(currentDifficulty: difficulty)
            #expect(snapshot.difficulty == difficulty.rawValue)
            let restored = GoTsumegoGame(difficulty: .easy)
            restored.restore(from: snapshot)
            #expect(restored.snapshot(currentDifficulty: difficulty).rows == snapshot.rows)
        }
    }
}
