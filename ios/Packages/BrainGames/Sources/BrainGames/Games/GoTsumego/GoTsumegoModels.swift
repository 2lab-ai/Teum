import Foundation

enum GoStone: Equatable {
    case empty
    case black
    case white
}

struct GoPos: Hashable, Equatable {
    let row: Int
    let col: Int
}

// Removed unused GoMove; puzzles are not solution-sequenced in current gameplay
