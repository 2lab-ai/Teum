import Foundation
@testable import BrainGames
import TeumCore
import Testing

struct MultiplicationGameTests {
    @Test("Multiplication: the product is the only right answer")
    func multiplication() {
        let game = MultiplicationGame(difficulty: .easy)
        #expect(game.question == "\(game.left) × \(game.right) = ?")
        #expect(game.isCorrect(String(game.left * game.right)))
        #expect(game.isCorrect(" \(game.left * game.right) "))
        #expect(!game.isCorrect(String(game.left * game.right + 1)))
        #expect(!game.isCorrect(""))
    }

    @Test("Multiplication factors grow with difficulty")
    func multiplicationRanges() {
        for _ in 0 ..< 200 {
            let easy = MultiplicationGame(difficulty: .easy)
            #expect((2 ... 9).contains(easy.left) && (2 ... 9).contains(easy.right))
            let medium = MultiplicationGame(difficulty: .medium)
            #expect((10 ... 50).contains(medium.left) && (10 ... 50).contains(medium.right))
            let hard = MultiplicationGame(difficulty: .hard)
            #expect((20 ... 99).contains(hard.left) && (20 ... 99).contains(hard.right))
        }
    }
}
