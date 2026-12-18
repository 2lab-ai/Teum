import TeumCore
import Foundation

@MainActor
public final class GoTsumegoGame: ObservableObject {
    public enum Difficulty { case easy, medium, hard }
    public enum Turn { case black, white }

    @Published private(set) var size: Int = 9
    @Published private(set) var board: [[GoStone]] = []
    @Published private(set) var isComplete: Bool = false
    @Published private(set) var didPlayerSurvive: Bool = false
    @Published private(set) var hintsAvailable: Int = 3
    @Published private(set) var playerMovesMade: Int = 0
    @Published private(set) var maxPlayerMoves: Int = 5
    @Published var errorMessage: String?
    @Published private(set) var turn: Turn = .black
    private var previousBoardHash: String = ""
    private var currentBoardHash: String = ""

    private let player: GoStone = .black
    private let opponent: GoStone = .white
    private var puzzle: GoTsumegoPuzzle!
    private var history: [([[GoStone]], Int, Int)] = [] // (board, moves, hints)

    public init(difficulty: Difficulty) { load(difficulty: difficulty) }

    public struct Snapshot: Codable {
        public let size: Int
        public let rows: [String]
        public let playerMovesMade: Int
        public let hintsAvailable: Int
        public let maxPlayerMoves: Int
        public let difficulty: String

        public init(size: Int, rows: [String], playerMovesMade: Int, hintsAvailable: Int, maxPlayerMoves: Int, difficulty: String) {
            self.size = size
            self.rows = rows
            self.playerMovesMade = playerMovesMade
            self.hintsAvailable = hintsAvailable
            self.maxPlayerMoves = maxPlayerMoves
            self.difficulty = difficulty
        }
    }

    public func snapshot(currentDifficulty: MiniGame.Difficulty) -> Snapshot {
        let rows = board.map { row in row.map { $0 == .black ? "b" : ($0 == .white ? "w" : ".") }.joined() }
        return Snapshot(size: size, rows: rows, playerMovesMade: playerMovesMade, hintsAvailable: hintsAvailable, maxPlayerMoves: maxPlayerMoves, difficulty: currentDifficulty.rawValue)
    }

    public func restore(from snap: Snapshot) {
        size = snap.size
        board = snap.rows.map { Array($0).map { ch in ch == "b" ? .black : (ch == "w" ? .white : .empty) } }
        playerMovesMade = snap.playerMovesMade
        hintsAvailable = snap.hintsAvailable
        maxPlayerMoves = snap.maxPlayerMoves
        isComplete = false
        didPlayerSurvive = false
        errorMessage = nil
        turn = .black
        previousBoardHash = ""
        currentBoardHash = boardHash(board)
    }

    func load(difficulty: Difficulty) {
        switch difficulty {
        case .easy:
            puzzle = .easy(); maxPlayerMoves = 3
        case .medium:
            puzzle = .medium(); maxPlayerMoves = 5
        case .hard:
            puzzle = .hard(); maxPlayerMoves = 8
        }
        size = puzzle.size
        board = Array(repeating: Array(repeating: .empty, count: size), count: size)
        for p in puzzle.initialBlack {
            board[p.row][p.col] = .black
        }
        for p in puzzle.initialWhite {
            board[p.row][p.col] = .white
        }
        isComplete = false
        didPlayerSurvive = false
        hintsAvailable = 3
        playerMovesMade = 0
        history.removeAll()
        errorMessage = nil
        turn = .black
        previousBoardHash = ""; currentBoardHash = boardHash(board)
    }

    // MARK: - Public actions

    func handleTap(row: Int, col: Int) {
        guard !isComplete else { return }
        guard turn == .black else { errorMessage = NSLocalizedString("brain_games.tsumego.illegal", comment: ""); return }
        let pos = GoPos(row: row, col: col)
        guard isLegalMove(player, at: pos) else {
            errorMessage = NSLocalizedString("brain_games.tsumego.illegal", comment: "")
            return
        }
        pushHistory()
        _ = place(player, at: pos)
        playerMovesMade += 1
        evaluateEndStates()
        guard !isComplete else { return }
        // White greedy response (single move), then return to Black
        turn = .white
        if let wm = greedyWhiteMove() { _ = place(opponent, at: wm) }
        turn = .black
        evaluateEndStates()
    }

    func requestHint() -> GoPos? {
        guard hintsAvailable > 0, !isComplete else { return nil }
        hintsAvailable -= 1
        // Suggest legal move that maximizes main group's liberties (simulate)
        var best: (GoPos, Int)?
        for pos in emptyPoints() where isLegalMove(player, at: pos) {
            if let b = simulatePlace(player, at: pos) {
                let libs = simMainGroupLiberties(in: b, color: player)
                if let cur = best {
                    if libs > cur.1 { best = (pos, libs) }
                } else {
                    best = (pos, libs)
                }
            }
        }
        return best?.0
    }

    func undo() {
        guard let last = history.popLast() else { return }
        board = last.0; playerMovesMade = last.1; hintsAvailable = last.2
        isComplete = false; didPlayerSurvive = false; errorMessage = nil
    }

    func reset() { load(difficulty: currentDifficulty()) }

    // MARK: - Go engine

    private func neighbors(of p: GoPos) -> [GoPos] {
        [GoPos(row: p.row - 1, col: p.col), GoPos(row: p.row + 1, col: p.col), GoPos(row: p.row, col: p.col - 1), GoPos(row: p.row, col: p.col + 1)].filter { inBounds($0) }
    }

    private func inBounds(_ p: GoPos) -> Bool { p.row >= 0 && p.col >= 0 && p.row < size && p.col < size }

    private func group(at p: GoPos) -> (stones: Set<GoPos>, liberties: Set<GoPos>) {
        let color = board[p.row][p.col]
        guard color != .empty else { return ([], []) }
        var visited: Set<GoPos> = []
        var liberties: Set<GoPos> = []
        var stack: [GoPos] = [p]
        while let cur = stack.popLast() {
            if visited.contains(cur) { continue }
            visited.insert(cur)
            for n in neighbors(of: cur) {
                let s = board[n.row][n.col]
                if s == .empty { liberties.insert(n) }
                else if s == color, !visited.contains(n) { stack.append(n) }
            }
        }
        return (visited, liberties)
    }

    private func isLegalMove(_ color: GoStone, at pos: GoPos) -> Bool {
        if !inBounds(pos) || board[pos.row][pos.col] != .empty { return false }
        guard let newBoard = simulatePlace(color, at: pos) else { return false }
        // Simple ko: disallow immediate previous position
        let hash = boardHash(newBoard)
        if hash == previousBoardHash { return false }
        return true
    }

    // Place with capture & suicide check. Returns true if legal and applied.
    @discardableResult
    private func place(_ color: GoStone, at pos: GoPos) -> Bool {
        guard inBounds(pos), board[pos.row][pos.col] == .empty else { return false }
        guard let newBoard = simulatePlace(color, at: pos) else { return false }
        // Ko guard: disallow immediate repetition
        let newHash = boardHash(newBoard)
        if newHash == previousBoardHash { return false }
        // Commit
        previousBoardHash = currentBoardHash
        currentBoardHash = newHash
        board = newBoard
        return true
    }

    // MARK: - Simulation helpers on local board copies

    private func simulatePlace(_ color: GoStone, at pos: GoPos) -> [[GoStone]]? {
        var b = board
        if !inBounds(pos) || b[pos.row][pos.col] != .empty { return nil }
        b[pos.row][pos.col] = color
        let opp: GoStone = (color == .black ? .white : .black)
        var capturedAny = false
        for n in neighbors(of: pos) where b[n.row][n.col] == opp {
            let g = simGroup(from: n, board: b)
            if g.liberties.isEmpty {
                for s in g.stones {
                    b[s.row][s.col] = .empty
                }
                capturedAny = true
            }
        }
        let myGroup = simGroup(from: pos, board: b)
        if myGroup.liberties.isEmpty, !capturedAny { return nil }
        return b
    }

    private func simGroup(from start: GoPos, board b: [[GoStone]]) -> (stones: Set<GoPos>, liberties: Set<GoPos>) {
        let color = b[start.row][start.col]
        guard color != .empty else { return ([], []) }
        var visited: Set<GoPos> = []
        var liberties: Set<GoPos> = []
        var stack: [GoPos] = [start]
        while let cur = stack.popLast() {
            if visited.contains(cur) { continue }
            visited.insert(cur)
            for n in neighbors(of: cur) {
                let s = b[n.row][n.col]
                if s == .empty { liberties.insert(n) }
                else if s == color, !visited.contains(n) { stack.append(n) }
            }
        }
        return (visited, liberties)
    }

    private func boardHash(_ b: [[GoStone]]) -> String {
        var out = String()
        out.reserveCapacity(size * size)
        for r in 0 ..< size {
            for c in 0 ..< size {
                switch b[r][c] {
                case .empty: out.append(".")
                case .black: out.append("b")
                case .white: out.append("w")
                }
            }
        }
        return out
    }

    private func emptyPoints() -> [GoPos] {
        var arr: [GoPos] = []
        for r in 0 ..< size {
            for c in 0 ..< size {
                if board[r][c] == .empty { arr.append(GoPos(row: r, col: c)) }
            }
        }
        return arr
    }

    private func mainGroup(color: GoStone) -> (stones: Set<GoPos>, liberties: Set<GoPos>)? {
        // Choose the largest connected group among initial puzzle stones of that color that still exists
        let seeds = (color == .black ? puzzle.initialBlack : puzzle.initialWhite).filter { inBounds($0) && board[$0.row][$0.col] == color }
        guard !seeds.isEmpty else { return nil }
        var best: (Set<GoPos>, Set<GoPos>)?
        for s in seeds {
            let g = group(at: s)
            if best == nil || g.stones.count > best!.0.count { best = (g.stones, g.liberties) }
        }
        return best
    }

    private func mainGroupLiberties(color: GoStone) -> Int {
        mainGroup(color: color)?.liberties.count ?? 0
    }

    private func simMainGroup(in b: [[GoStone]], color: GoStone) -> (stones: Set<GoPos>, liberties: Set<GoPos>)? {
        let seeds = (color == .black ? puzzle.initialBlack : puzzle.initialWhite).filter { inBounds($0) && b[$0.row][$0.col] == color }
        guard !seeds.isEmpty else { return nil }
        var best: (Set<GoPos>, Set<GoPos>)?
        for s in seeds {
            let g = simGroup(from: s, board: b)
            if best == nil || g.stones.count > best!.0.count { best = (g.stones, g.liberties) }
        }
        return best
    }

    private func simMainGroupLiberties(in b: [[GoStone]], color: GoStone) -> Int {
        simMainGroup(in: b, color: color)?.liberties.count ?? 0
    }

    private func twoEyesFormed(for color: GoStone) -> Bool {
        guard let g = mainGroup(color: color) else { return false }
        // Candidate eyes: empty points whose orthogonal neighbors are all this color or off-board
        var eyes: [GoPos] = []
        for r in 0 ..< size {
            for c in 0 ..< size where board[r][c] == .empty {
                let p = GoPos(row: r, col: c)
                let ns = [GoPos(row: r - 1, col: c), GoPos(row: r + 1, col: c), GoPos(row: r, col: c - 1), GoPos(row: r, col: c + 1)]
                var ok = true
                for n in ns {
                    if inBounds(n) {
                        if board[n.row][n.col] != color { ok = false; break }
                    }
                }
                if ok { eyes.append(p) }
            }
        }
        // Require at least 2 distinct eye points adjacent to the group
        let eyeCount = eyes.filter { eye in neighbors(of: eye).contains { g.stones.contains($0) } }.count
        return eyeCount >= 2
    }

    private func greedyWhiteMove() -> GoPos? {
        // Evaluate legal white moves: prefer capturing main black group; else minimize its liberties
        let moves = emptyPoints().filter { isLegalMove(opponent, at: $0) }
        guard !moves.isEmpty else { return nil }
        var best: (GoPos, Int, Bool)? // pos, liberties, captured
        for m in moves {
            if let b = simulatePlace(opponent, at: m) {
                let blackGroup = simMainGroup(in: b, color: player)
                let captured = (blackGroup == nil)
                let libs = blackGroup?.liberties.count ?? 0
                if let cur = best {
                    if captured, !cur.2 { best = (m, libs, true) }
                    else if captured == cur.2, libs < cur.1 { best = (m, libs, captured) }
                } else {
                    best = (m, libs, captured)
                }
            }
        }
        return best?.0
    }

    private func evaluateEndStates() {
        // Loss: main black group captured
        if mainGroup(color: player) == nil {
            isComplete = true; didPlayerSurvive = false; return
        }
        // Win: two eyes achieved within moves
        if twoEyesFormed(for: player) {
            isComplete = true; didPlayerSurvive = true; return
        }
        // Moves exhausted -> fail
        if playerMovesMade >= maxPlayerMoves {
            isComplete = true; didPlayerSurvive = false
        }
    }

    private func currentDifficulty() -> Difficulty {
        switch maxPlayerMoves { case 3: .easy; case 5: .medium; case 8: .hard; default: .medium }
    }

    private func pushHistory() { history.append((board, playerMovesMade, hintsAvailable)) }
}

extension MiniGame.Difficulty { var asTsumego: GoTsumegoGame.Difficulty { switch self { case .easy: .easy; case .medium: .medium; case .hard: .hard } } }
