import Foundation

struct GoTsumegoPuzzle {
    let size: Int
    let initialBlack: [GoPos]
    let initialWhite: [GoPos]

    static func easy() -> GoTsumegoPuzzle {
        // 5x5, 3 black moves to live (predefined sequence)
        // Schematic position focuses on a corner life scenario.
        let size = 5
        return GoTsumegoPuzzle(
            size: size,
            initialBlack: [GoPos(row: 0, col: 1), GoPos(row: 1, col: 0), GoPos(row: 1, col: 2)],
            initialWhite: [GoPos(row: 0, col: 2), GoPos(row: 2, col: 0), GoPos(row: 2, col: 2)]
        )
    }

    static func medium() -> GoTsumegoPuzzle {
        // 9x9, ~5 black moves
        let size = 9
        return GoTsumegoPuzzle(
            size: size,
            initialBlack: [GoPos(row: 1, col: 1), GoPos(row: 1, col: 2), GoPos(row: 2, col: 1)],
            initialWhite: [GoPos(row: 0, col: 1), GoPos(row: 0, col: 2), GoPos(row: 1, col: 3), GoPos(row: 3, col: 1)]
        )
    }

    static func hard() -> GoTsumegoPuzzle {
        // 9x9, ~8 black moves
        let size = 9
        return GoTsumegoPuzzle(
            size: size,
            initialBlack: [GoPos(row: 6, col: 1), GoPos(row: 7, col: 2), GoPos(row: 6, col: 2)],
            initialWhite: [GoPos(row: 5, col: 1), GoPos(row: 5, col: 2), GoPos(row: 6, col: 3), GoPos(row: 7, col: 1)]
        )
    }
}
