import Foundation
import TeumCore

/// The multiplication mini-game: one "a × b = ?" question, answered by typing the product.
public struct MultiplicationGame: Sendable {
    public let left: Int
    public let right: Int

    public var question: String { "\(left) × \(right) = ?" }

    /// Factors from 2–9 (easy), 10–50 (medium) or 20–99 (hard).
    public init(difficulty: MiniGame.Difficulty) {
        var generator = SystemRandomNumberGenerator()
        self.init(difficulty: difficulty, using: &generator)
    }

    public init(difficulty: MiniGame.Difficulty, using generator: inout some RandomNumberGenerator) {
        let range = switch difficulty {
        case .easy: 2 ... 9
        case .medium: 10 ... 50
        case .hard: 20 ... 99
        }
        left = Int.random(in: range, using: &generator)
        right = Int.random(in: range, using: &generator)
    }

    /// True when `answer`, with surrounding spaces ignored, is the product.
    public func isCorrect(_ answer: String) -> Bool {
        Int(answer.trimmingCharacters(in: .whitespaces)) == left * right
    }
}
