import TeumCore
import SwiftUI

@MainActor
public class ColorQueensViewModel: ObservableObject {
    @Published public var game: ColorQueensGame
    @Published public var selectedPosition: ColorQueensGame.Position?
    @Published public var showingHint: Bool = false
    @Published public var hintPosition: ColorQueensGame.Position?
    @Published public var validationResult: ColorQueensGame.ValidationResult?
    @Published public var isComplete: Bool = false
    @Published public private(set) var canUndo: Bool = false
    @Published public private(set) var userMoveCount: Int = 0
    @Published public private(set) var elapsedSeconds: Int = 0

    public let difficulty: ColorQueensGame.Difficulty

    // Region colors - colorblind friendly palette (>= 10 colors)
    public let regionColors: [Color] = [
        Color(red: 0.70, green: 0.60, blue: 0.85), // Purple
        Color(red: 1.00, green: 0.60, blue: 0.48), // Orange
        Color(red: 0.56, green: 0.93, blue: 0.56), // Green
        Color(red: 1.00, green: 1.00, blue: 0.62), // Yellow
        Color(red: 0.53, green: 0.81, blue: 0.92), // Blue
        Color(red: 1.00, green: 0.71, blue: 0.76), // Pink
        Color(red: 0.96, green: 0.87, blue: 0.70), // Beige
        Color(red: 0.75, green: 0.75, blue: 0.75), // Gray
        Color(red: 1.00, green: 0.85, blue: 0.73), // Peach
        Color(red: 0.80, green: 0.90, blue: 1.00), // Light Blue
        Color(red: 0.90, green: 0.80, blue: 1.00), // Lavender
        Color(red: 0.80, green: 1.00, blue: 0.80), // Mint
    ]

    public init(difficulty: ColorQueensGame.Difficulty) {
        self.difficulty = difficulty
        game = ColorQueensGame(difficulty: difficulty)
    }

    public init(game: ColorQueensGame, difficulty: ColorQueensGame.Difficulty) {
        self.difficulty = difficulty
        self.game = game
    }

    // MARK: - Game Actions

    private enum MoveAction: Hashable {
        case toggledQueen(ColorQueensGame.Position, hadMarkBefore: Bool)
        case toggledMark(ColorQueensGame.Position)
    }

    private var moveStack: [MoveAction] = []
    private var timer: Timer?

    public func startTimer() {
        stopTimer()
        elapsedSeconds = 0
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.elapsedSeconds += 1 }
        }
    }

    public func stopTimer() { timer?.invalidate(); timer = nil }

    public func handleTap(at position: ColorQueensGame.Position) {
        // Single tap: toggle between empty -> X -> empty
        // or place queen if coming from hint
        let prevState = game.board.cellState(at: position)
        if hintPosition == position {
            // Place queen from hint
            if game.toggleQueen(at: position) {
                moveStack.append(.toggledQueen(position, hadMarkBefore: prevState == .marked))
                userMoveCount += 1
                canUndo = !moveStack.isEmpty
            }
            hintPosition = nil
            showingHint = false
        } else if prevState == .queen, !game.board.prePlaced.contains(position) {
            if game.toggleQueen(at: position) {
                moveStack.append(.toggledQueen(position, hadMarkBefore: false))
                userMoveCount += 1
                canUndo = !moveStack.isEmpty
            }
        } else if prevState == .marked {
            if game.toggleMark(at: position) {
                moveStack.append(.toggledMark(position))
                userMoveCount += 1
                canUndo = !moveStack.isEmpty
            }
        } else if prevState == .empty {
            if game.toggleMark(at: position) {
                moveStack.append(.toggledMark(position))
                userMoveCount += 1
                canUndo = !moveStack.isEmpty
            }
        }

        checkCompletion()
    }

    public func handleDoubleTap(at position: ColorQueensGame.Position) {
        // Double tap: place/remove queen
        let prevState = game.board.cellState(at: position)
        if prevState == .queen {
            if !game.board.prePlaced.contains(position) {
                if game.toggleQueen(at: position) {
                    moveStack.append(.toggledQueen(position, hadMarkBefore: false))
                    userMoveCount += 1
                    canUndo = !moveStack.isEmpty
                }
            }
        } else {
            if game.toggleQueen(at: position) {
                moveStack.append(.toggledQueen(position, hadMarkBefore: prevState == .marked))
                userMoveCount += 1
                canUndo = !moveStack.isEmpty
            }
        }

        checkCompletion()
    }

    // Continuous marking during drag: only places marks, never removes
    public func dragMark(at position: ColorQueensGame.Position) {
        let prevState = game.board.cellState(at: position)
        guard prevState == .empty else { return }
        if game.toggleMark(at: position) {
            moveStack.append(.toggledMark(position))
            userMoveCount += 1
            canUndo = !moveStack.isEmpty
        }
        // Do not trigger validation aggressively during drag; caller may validate separately
    }

    public func reset() {
        game.reset()
        selectedPosition = nil
        showingHint = false
        hintPosition = nil
        validationResult = nil
        isComplete = false
        moveStack.removeAll(); canUndo = false; userMoveCount = 0
        elapsedSeconds = 0
    }

    public func undo() {
        guard let last = moveStack.popLast() else { return }
        switch last {
        case let .toggledQueen(pos, hadMarkBefore):
            // Revert queen toggle
            _ = game.toggleQueen(at: pos)
            if hadMarkBefore {
                // Restore previous mark (domain will count this as a move)
                _ = game.toggleMark(at: pos)
            }
        case let .toggledMark(pos):
            _ = game.toggleMark(at: pos)
        }
        userMoveCount = max(0, userMoveCount - 1)
        canUndo = !moveStack.isEmpty
        validationResult = nil
        isComplete = false
    }

    public func newPuzzle() {
        game = ColorQueensGame(difficulty: difficulty)
        selectedPosition = nil
        showingHint = false
        hintPosition = nil
        validationResult = nil
        isComplete = false
    }

    public func requestHint() {
        guard !showingHint else { return }

        if let hint = game.getHint() {
            hintPosition = hint
            showingHint = true

            // Auto-hide hint after 3 seconds
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                self.showingHint = false
            }
        }
    }

    public func validate() {
        validationResult = game.validate()
    }

    private func checkCompletion() {
        // Auto-validate based on difficulty
        switch difficulty {
        case .easy:
            // Always show validation
            validate()
        case .medium:
            // Show validation after each placement
            if !game.board.queens.isEmpty {
                validate()
            }
        case .hard:
            // Only validate when board is full
            if game.board.queens.count == game.board.size {
                validate()
            }
        case .expert:
            // Never auto-validate
            break
        }

        isComplete = game.isComplete()
    }

    // MARK: - Helper Methods

    public func cellColor(at position: ColorQueensGame.Position) -> Color {
        let regionId = game.board.regionColor(at: position)
        guard regionId >= 0, regionId < regionColors.count else {
            return Color.gray
        }
        return regionColors[regionId]
    }

    public func isConflicting(_ position: ColorQueensGame.Position) -> Bool {
        guard let result = validationResult else { return false }
        return result.conflicts.contains(position)
    }

    public func canPlaceQueen(at position: ColorQueensGame.Position) -> Bool {
        // Check if this position would be valid for a queen
        var testGame = game
        if testGame.toggleQueen(at: position) {
            let result = testGame.validate()
            return result.conflicts.isEmpty
        }
        return false
    }
}
