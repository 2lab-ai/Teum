import Foundation

public struct ColorQueensGame: Sendable {
    public struct Position: Hashable, Sendable {
        public let row: Int
        public let col: Int

        public init(row: Int, col: Int) {
            self.row = row
            self.col = col
        }
    }

    public enum CellState: Sendable {
        case empty
        case queen
        case marked // X mark indicating "no queen here"
    }

    public enum Difficulty: String, CaseIterable, Sendable {
        case easy = "Easy"
        case medium = "Medium"
        case hard = "Hard"
        case expert = "Expert"

        public var boardSize: Int {
            switch self {
            case .easy: 6
            case .medium: 8
            case .hard: 10
            case .expert: 10
            }
        }

        public var prePlacedQueens: Int {
            switch self {
            case .easy: 2
            case .medium: 1
            case .hard: 1
            case .expert: 0
            }
        }

        public var availableHints: Int {
            switch self {
            case .easy: 99
            case .medium: 3
            case .hard: 1
            case .expert: 0
            }
        }
    }

    public struct Board: Sendable {
        public let size: Int
        public let regions: [[Int]] // Region ID for each cell
        public var queens: Set<Position>
        public var marks: Set<Position> // X marks
        public let prePlaced: Set<Position> // Initial queens that can't be removed
        public let solution: Set<Position> // Complete solution for hints

        public init(size: Int, regions: [[Int]], prePlaced: Set<Position> = [], solution: Set<Position> = []) {
            self.size = size
            self.regions = regions
            queens = prePlaced
            marks = []
            self.prePlaced = prePlaced
            self.solution = solution
        }

        public func cellState(at position: Position) -> CellState {
            if queens.contains(position) {
                .queen
            } else if marks.contains(position) {
                .marked
            } else {
                .empty
            }
        }

        public func regionColor(at position: Position) -> Int {
            guard position.row >= 0, position.row < size,
                  position.col >= 0, position.col < size
            else {
                return 0
            }
            return regions[position.row][position.col]
        }
    }

    public struct ValidationResult: Sendable {
        public let isValid: Bool
        public let conflicts: Set<Position>
        public let message: String?

        public static let valid = ValidationResult(isValid: true, conflicts: [], message: nil)
    }

    // MARK: - Public Properties

    public private(set) var board: Board
    public let difficulty: Difficulty
    public private(set) var moveCount: Int = 0
    public private(set) var hintsUsed: Int = 0
    public let maxHints: Int

    // MARK: - Initialization

    public init(difficulty: Difficulty) {
        self.difficulty = difficulty
        maxHints = difficulty.availableHints

        // Generate puzzle for the difficulty
        let puzzle = ColorQueensGenerator.generatePuzzle(difficulty: difficulty)
        board = puzzle
    }

    // MARK: - Game Actions

    public mutating func toggleQueen(at position: Position) -> Bool {
        // Can't modify pre-placed queens
        if board.prePlaced.contains(position) {
            return false
        }

        if board.queens.contains(position) {
            board.queens.remove(position)
            board.marks.remove(position) // Clear mark if any
        } else {
            board.queens.insert(position)
            board.marks.remove(position) // Clear mark when placing queen
        }

        moveCount += 1
        return true
    }

    public mutating func toggleMark(at position: Position) -> Bool {
        // Can't mark cells with pre-placed queens
        if board.prePlaced.contains(position) {
            return false
        }

        // Can't mark cells with queens
        if board.queens.contains(position) {
            return false
        }

        if board.marks.contains(position) {
            board.marks.remove(position)
        } else {
            board.marks.insert(position)
        }

        moveCount += 1
        return true
    }

    public mutating func reset() {
        board.queens = board.prePlaced
        board.marks = []
        moveCount = 0
        hintsUsed = 0
    }

    // MARK: - Validation

    public func validate() -> ValidationResult {
        var conflicts = Set<Position>()
        var messages: [String] = []

        // Check if all positions are filled
        if board.queens.count != board.size {
            messages.append("Place \(board.size - board.queens.count) more queens")
        }

        // Check row constraints
        var rowCounts = [Int: Int]()
        for queen in board.queens {
            rowCounts[queen.row, default: 0] += 1
        }
        for (row, count) in rowCounts where count > 1 {
            messages.append("Row \(row + 1) has \(count) queens")
            conflicts.formUnion(board.queens.filter { $0.row == row })
        }

        // Check column constraints
        var colCounts = [Int: Int]()
        for queen in board.queens {
            colCounts[queen.col, default: 0] += 1
        }
        for (col, count) in colCounts where count > 1 {
            messages.append("Column \(col + 1) has \(count) queens")
            conflicts.formUnion(board.queens.filter { $0.col == col })
        }

        // Check region constraints
        var regionCounts = [Int: Int]()
        for queen in board.queens {
            let region = board.regionColor(at: queen)
            regionCounts[region, default: 0] += 1
        }
        for (region, count) in regionCounts where count > 1 {
            messages.append("Region \(region) has \(count) queens")
            conflicts.formUnion(board.queens.filter { board.regionColor(at: $0) == region })
        }

        // Check attack constraints (row/col like queen, diagonals like king)
        let queensArray = Array(board.queens)
        for i in 0 ..< queensArray.count {
            for j in (i + 1) ..< queensArray.count {
                let q1 = queensArray[i]
                let q2 = queensArray[j]

                if isAttacking(q1, q2) {
                    conflicts.insert(q1)
                    conflicts.insert(q2)
                    messages.append("Queens are attacking each other")
                    break
                }
            }
        }

        let isValid = conflicts.isEmpty && board.queens.count == board.size
        let message = messages.isEmpty ? nil : messages.joined(separator: ", ")

        return ValidationResult(isValid: isValid, conflicts: conflicts, message: message)
    }

    private func isAttacking(_ q1: Position, _ q2: Position) -> Bool {
        // Same row or column (queen-like)
        if q1.row == q2.row || q1.col == q2.col { return true }
        // Diagonals only adjacent (king-like)
        let rowDiff = abs(q1.row - q2.row)
        let colDiff = abs(q1.col - q2.col)
        return rowDiff == 1 && colDiff == 1
    }

    // MARK: - Hints

    public mutating func getHint() -> Position? {
        guard hintsUsed < maxHints else { return nil }

        // Find a position from the solution that's not yet placed
        for solutionQueen in board.solution {
            if !board.queens.contains(solutionQueen) {
                hintsUsed += 1
                return solutionQueen
            }
        }

        return nil
    }

    public func getPossiblePositions(for row: Int? = nil, col: Int? = nil) -> Set<Position> {
        var possible = Set<Position>()

        for r in 0 ..< board.size {
            if let row, r != row { continue }

            for c in 0 ..< board.size {
                if let col, c != col { continue }

                let pos = Position(row: r, col: c)
                if canPlaceQueen(at: pos) {
                    possible.insert(pos)
                }
            }
        }

        return possible
    }

    private func canPlaceQueen(at position: Position) -> Bool {
        // Check if position is already occupied
        if board.queens.contains(position) {
            return false
        }

        // Check row and column
        for queen in board.queens {
            if queen.row == position.row || queen.col == position.col {
                return false
            }

            // Check diagonals (king-like: only adjacent cell conflicts)
            if abs(queen.row - position.row) == 1, abs(queen.col - position.col) == 1 {
                return false
            }
        }

        // Check region constraint
        let region = board.regionColor(at: position)
        for queen in board.queens {
            if board.regionColor(at: queen) == region {
                return false
            }
        }

        return true
    }

    public func isComplete() -> Bool {
        validate().isValid
    }
}

// MARK: - Puzzle Generator

public enum ColorQueensGenerator {
    public static func generatePuzzle(difficulty: ColorQueensGame.Difficulty) -> ColorQueensGame.Board {
        let size = difficulty.boardSize
        // Step 1: generate a valid solution (one per row/col, no adjacent diagonals)
        let solution = generateSolution(size: size) ?? Set<ColorQueensGame.Position>()
        // Step 2: generate regions by randomized multi-source growth from queens
        let regions = generateRegionsByGrowth(size: size, seeds: Array(solution))
        // Step 3: select pre-placed queens
        let prePlaced = selectPrePlacedQueens(from: solution, count: difficulty.prePlacedQueens)
        return ColorQueensGame.Board(size: size, regions: regions, prePlaced: prePlaced, solution: solution)
    }

    // Backtracking permutation with local adjacency constraint on neighboring rows
    private static func generateSolution(size: Int) -> Set<ColorQueensGame.Position>? {
        var cols = Array(repeating: -1, count: size)
        var usedCols = Set<Int>()

        func backtrack(_ row: Int) -> Bool {
            if row == size { return true }
            var candidates = Array(0 ..< size)
            candidates.shuffle()
            for c in candidates where !usedCols.contains(c) {
                if row > 0 {
                    let prev = cols[row - 1]
                    if abs(prev - c) == 1 { continue } // forbid adjacent diagonal with previous row
                }
                cols[row] = c
                usedCols.insert(c)
                if backtrack(row + 1) { return true }
                usedCols.remove(c)
                cols[row] = -1
            }
            return false
        }

        guard backtrack(0) else { return nil }
        var set = Set<ColorQueensGame.Position>()
        for r in 0 ..< size {
            set.insert(ColorQueensGame.Position(row: r, col: cols[r]))
        }
        return set
    }

    // Grow exactly `size` regions from queen seed positions
    private static func generateRegionsByGrowth(size: Int, seeds: [ColorQueensGame.Position]) -> [[Int]] {
        var regions = Array(repeating: Array(repeating: -1, count: size), count: size)
        let regionCount = min(seeds.count, size)
        var frontiers: [[ColorQueensGame.Position]] = Array(repeating: [], count: regionCount)

        // Assign seeds as initial cells and frontiers
        let orderedSeeds = Array(seeds.prefix(regionCount)).sorted { lhs, rhs in
            lhs.row == rhs.row ? lhs.col < rhs.col : lhs.row < rhs.row
        }
        for (rid, pos) in orderedSeeds.enumerated() {
            regions[pos.row][pos.col] = rid
            frontiers[rid] = [pos]
        }

        func neighbors(of p: ColorQueensGame.Position) -> [ColorQueensGame.Position] {
            var arr: [ColorQueensGame.Position] = []
            if p.row > 0 { arr.append(.init(row: p.row - 1, col: p.col)) }
            if p.row < size - 1 { arr.append(.init(row: p.row + 1, col: p.col)) }
            if p.col > 0 { arr.append(.init(row: p.row, col: p.col - 1)) }
            if p.col < size - 1 { arr.append(.init(row: p.row, col: p.col + 1)) }
            return arr
        }

        func unassignedNeighbors(for region: Int) -> [ColorQueensGame.Position] {
            var set: Set<ColorQueensGame.Position> = []
            for p in frontiers[region] {
                for n in neighbors(of: p) where regions[n.row][n.col] == -1 {
                    set.insert(n)
                }
            }
            return Array(set)
        }

        func anyUnassigned() -> Bool {
            for r in 0 ..< size {
                if regions[r].contains(-1) { return true }
            }
            return false
        }

        // Random multi-source BFS growth
        while anyUnassigned() {
            let rid = Int.random(in: 0 ..< regionCount)
            let remaining = regions.flatMap { $0 }.filter { $0 == -1 }.count
            let steps = max(1, min(10, remaining))
            var expanded = 0
            while expanded < steps {
                var candidates = unassignedNeighbors(for: rid)
                if candidates.isEmpty {
                    // If frontier stalled, rebuild from all cells of this region
                    frontiers[rid] = []
                    for r in 0 ..< size {
                        for c in 0 ..< size where regions[r][c] == rid {
                            frontiers[rid].append(.init(row: r, col: c))
                        }
                    }
                    candidates = unassignedNeighbors(for: rid)
                    if candidates.isEmpty { break }
                }
                let pick = candidates.randomElement()!
                regions[pick.row][pick.col] = rid
                frontiers[rid].append(pick)
                expanded += 1
            }
        }

        return regions
    }

    private static func selectPrePlacedQueens(from solution: Set<ColorQueensGame.Position>, count: Int) -> Set<ColorQueensGame.Position> {
        guard !solution.isEmpty else { return [] }
        return Set(solution.shuffled().prefix(count))
    }
}
