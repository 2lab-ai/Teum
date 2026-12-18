import Foundation

// Lightweight UCT/MCTS agent for 9x9 Tsumego
// Focus: quick hints under tight budgets; no legacy rules, no external deps.

struct TsumegoAIConfig {
    let simulationLimit: Int
    let timeLimitMs: Int?
    let explorationC: Double

    init(simulationLimit: Int = 10000, timeLimitMs: Int? = 250, explorationC: Double = sqrt(2.0)) {
        self.simulationLimit = simulationLimit
        self.timeLimitMs = timeLimitMs
        self.explorationC = explorationC
    }
}

enum AITurn { case black, white }

private struct AIState: Hashable {
    let size: Int
    let board: [[GoStone]]
    let turn: AITurn
    let movesLeft: Int // black moves remaining

    func hash(into hasher: inout Hasher) {
        hasher.combine(size)
        for r in 0 ..< size {
            for c in 0 ..< size {
                let v: UInt8
                switch board[r][c] { case .empty: v = 0; case .black: v = 1; case .white: v = 2 }
                hasher.combine(v)
            }
        }
        hasher.combine(turn == .black ? 1 : 2)
        hasher.combine(movesLeft)
    }

    static func == (lhs: AIState, rhs: AIState) -> Bool {
        if lhs.size != rhs.size || lhs.turn != rhs.turn || lhs.movesLeft != rhs.movesLeft { return false }
        for r in 0 ..< lhs.size {
            for c in 0 ..< lhs.size {
                if lhs.board[r][c] != rhs.board[r][c] { return false }
            }
        }
        return true
    }
}

private final class Node {
    let state: AIState
    var visits: Int = 0
    var wins: Double = 0 // from black perspective
    var children: [GoPos: Node] = [:]
    var untried: [GoPos]
    let parent: Node?

    init(state: AIState, legalMoves: [GoPos], parent: Node?) {
        self.state = state
        self.parent = parent
        untried = legalMoves
    }
}

enum GoTsumegoAI {
    static func suggestMove(board: [[GoStone]], size: Int, movesLeft: Int, config: TsumegoAIConfig = TsumegoAIConfig()) -> GoPos? {
        let rootState = AIState(size: size, board: board, turn: .black, movesLeft: movesLeft)
        var root = Node(state: rootState, legalMoves: legalMoves(in: rootState), parent: nil)
        guard !root.untried.isEmpty else { return nil }

        let start = DispatchTime.now().uptimeNanoseconds
        let timeBudgetNs: UInt64? = config.timeLimitMs.map { UInt64($0) * 1_000_000 }
        var sims = 0

        while sims < config.simulationLimit {
            if let timeBudgetNs, DispatchTime.now().uptimeNanoseconds - start > timeBudgetNs { break }
            sims += 1

            // Selection
            var node = root
            var state = node.state
            while node.untried.isEmpty, !node.children.isEmpty {
                // UCT select
                let total = Double(max(1, node.visits))
                let selected = node.children.max { a, b in
                    let uctA = uctValue(wins: a.value.wins, visits: a.value.visits, total: total, c: config.explorationC)
                    let uctB = uctValue(wins: b.value.wins, visits: b.value.visits, total: total, c: config.explorationC)
                    return uctA < uctB
                }
                if let (move, child) = selected {
                    node = child
                    if let s = apply(move: move, in: state) { state = s } else { break }
                } else { break }
            }

            // Expansion
            if !isTerminal(state), !node.untried.isEmpty {
                let move = expansionPolicy(from: state, moves: &node.untried)
                if let newState = apply(move: move, in: state) {
                    let childLegal = legalMoves(in: newState)
                    let child = Node(state: newState, legalMoves: childLegal, parent: node)
                    node.children[move] = child
                    node = child
                    state = newState
                }
            }

            // Simulation
            let result = rollout(from: state)

            // Backpropagation
            var bnode: Node? = node
            while let n = bnode {
                n.visits += 1
                n.wins += result // black perspective: 1 if two eyes achieved, 0 otherwise
                bnode = n.parent
            }
        }

        // Pick most visited child
        let best = root.children.max { a, b in a.value.visits < b.value.visits }?.key
        return best ?? root.untried.randomElement()
    }

    // MARK: - UCT helpers

    private static func uctValue(wins: Double, visits: Int, total: Double, c: Double) -> Double {
        if visits == 0 { return Double.infinity }
        let mean = wins / Double(visits)
        let explore = c * sqrt(log(total) / Double(visits))
        return mean + explore
    }

    // Prefer moves adjacent to largest black group first; otherwise random
    private static func expansionPolicy(from state: AIState, moves: inout [GoPos]) -> GoPos {
        guard let main = largestGroup(of: .black, in: state.board, size: state.size) else { return moves.removeLast() }
        let adj = Set(main.stones.flatMap { neighbors(of: $0, size: state.size) }).intersection(Set(moves))
        if let m = adj.randomElement(), let idx = moves.firstIndex(of: m) { return moves.remove(at: idx) }
        return moves.removeLast()
    }

    // MARK: - Rollout

    private static func rollout(from start: AIState) -> Double {
        var state = start
        var steps = 0
        let maxSteps = max(1, start.movesLeft * 2 + 4)

        while !isTerminal(state), steps < maxSteps {
            steps += 1
            guard let move = (state.turn == .black ? policyBlack(state) : policyWhite(state)) else { break }
            if let newState = apply(move: move, in: state) { state = newState } else { break }
        }

        // Result from Black perspective
        if hasTwoEyes(for: .black, in: state.board, size: state.size) { return 1.0 }
        return 0.0
    }

    // Black rollout: prefer increasing liberties for main group; avoid suicide
    private static func policyBlack(_ state: AIState) -> GoPos? {
        let legal = legalMoves(in: state)
        guard !legal.isEmpty else { return nil }
        guard let main = largestGroup(of: .black, in: state.board, size: state.size) else { return legal.randomElement() }
        var best: (GoPos, Int)?
        for m in legal {
            if let nb = simulatePlace(color: .black, at: m, on: state.board, size: state.size) {
                let libs = groupLiberties(for: main.stones, on: nb, size: state.size)
                if best == nil || libs > best!.1 { best = (m, libs) }
            }
        }
        return best?.0 ?? legal.randomElement()
    }

    // White rollout: greedy minimize black liberties; capture if possible
    private static func policyWhite(_ state: AIState) -> GoPos? {
        let legal = legalMoves(in: state)
        guard !legal.isEmpty else { return nil }
        var best: (GoPos, Int, Bool)? // move, libs, captured
        for m in legal {
            if let nb = simulatePlace(color: .white, at: m, on: state.board, size: state.size) {
                if let blackMain = largestGroup(of: .black, in: nb, size: state.size) {
                    let libs = blackMain.liberties.count
                    let captured = false
                    if let cur = best {
                        if cur.2 == false, captured { best = (m, libs, true) }
                        else if captured == cur.2, libs < cur.1 { best = (m, libs, captured) }
                    } else { best = (m, libs, captured) }
                } else {
                    // No black main group -> captured
                    return m
                }
            }
        }
        return best?.0 ?? legal.randomElement()
    }

    // MARK: - Game rules and utilities

    private static func isTerminal(_ state: AIState) -> Bool {
        // Loss if no black stones remain or no moves left (and no two eyes)
        if !hasAnyStone(.black, in: state.board, size: state.size) { return true }
        if hasTwoEyes(for: .black, in: state.board, size: state.size) { return true }
        if state.turn == .black, state.movesLeft <= 0 { return true }
        return false
    }

    private static func legalMoves(in state: AIState) -> [GoPos] {
        var arr: [GoPos] = []
        for r in 0 ..< state.size {
            for c in 0 ..< state.size where state.board[r][c] == .empty {
                let color: GoStone = (state.turn == .black ? .black : .white)
                if simulatePlace(color: color, at: GoPos(row: r, col: c), on: state.board, size: state.size) != nil {
                    arr.append(GoPos(row: r, col: c))
                }
            }
        }
        return arr
    }

    private static func apply(move: GoPos, in state: AIState) -> AIState? {
        let color: GoStone = (state.turn == .black ? .black : .white)
        guard let nb = simulatePlace(color: color, at: move, on: state.board, size: state.size) else { return nil }
        let nextTurn: AITurn = (state.turn == .black ? .white : .black)
        let nextMovesLeft = state.turn == .black ? max(0, state.movesLeft - 1) : state.movesLeft
        return AIState(size: state.size, board: nb, turn: nextTurn, movesLeft: nextMovesLeft)
    }

    private static func inBounds(_ p: GoPos, size: Int) -> Bool { p.row >= 0 && p.col >= 0 && p.row < size && p.col < size }

    private static func neighbors(of p: GoPos, size: Int) -> [GoPos] {
        [GoPos(row: p.row - 1, col: p.col), GoPos(row: p.row + 1, col: p.col), GoPos(row: p.row, col: p.col - 1), GoPos(row: p.row, col: p.col + 1)].filter { inBounds($0, size: size) }
    }

    private static func simulatePlace(color: GoStone, at pos: GoPos, on board: [[GoStone]], size: Int) -> [[GoStone]]? {
        var b = board
        if !inBounds(pos, size: size) || b[pos.row][pos.col] != .empty { return nil }
        b[pos.row][pos.col] = color
        let opp: GoStone = (color == .black ? .white : .black)
        var capturedAny = false
        for n in neighbors(of: pos, size: size) where b[n.row][n.col] == opp {
            let g = simGroup(from: n, on: b, size: size)
            if g.liberties.isEmpty {
                for s in g.stones {
                    b[s.row][s.col] = .empty
                }
                capturedAny = true
            }
        }
        let myGroup = simGroup(from: pos, on: b, size: size)
        if myGroup.liberties.isEmpty, !capturedAny { return nil }
        return b
    }

    private static func simGroup(from start: GoPos, on b: [[GoStone]], size: Int) -> (stones: Set<GoPos>, liberties: Set<GoPos>) {
        let color = b[start.row][start.col]
        guard color != .empty else { return ([], []) }
        var visited: Set<GoPos> = []
        var liberties: Set<GoPos> = []
        var stack: [GoPos] = [start]
        while let cur = stack.popLast() {
            if visited.contains(cur) { continue }
            visited.insert(cur)
            for n in neighbors(of: cur, size: size) {
                let s = b[n.row][n.col]
                if s == .empty { liberties.insert(n) }
                else if s == color, !visited.contains(n) { stack.append(n) }
            }
        }
        return (visited, liberties)
    }

    private static func largestGroup(of color: GoStone, in b: [[GoStone]], size: Int) -> (stones: Set<GoPos>, liberties: Set<GoPos>)? {
        var visited: Set<GoPos> = []
        var best: (Set<GoPos>, Set<GoPos>)?
        for r in 0 ..< size {
            for c in 0 ..< size where b[r][c] == color && !visited.contains(GoPos(row: r, col: c)) {
                let g = simGroup(from: GoPos(row: r, col: c), on: b, size: size)
                visited.formUnion(g.stones)
                if best == nil || g.stones.count > best!.0.count { best = g }
            }
        }
        return best
    }

    private static func groupLiberties(for stones: Set<GoPos>, on b: [[GoStone]], size: Int) -> Int {
        var libs: Set<GoPos> = []
        for s in stones {
            libs.formUnion(simGroup(from: s, on: b, size: size).liberties)
        }
        return libs.count
    }

    private static func hasAnyStone(_ color: GoStone, in b: [[GoStone]], size: Int) -> Bool {
        for r in 0 ..< size {
            for c in 0 ..< size where b[r][c] == color {
                return true
            }
        }
        return false
    }

    private static func hasTwoEyes(for color: GoStone, in b: [[GoStone]], size: Int) -> Bool {
        guard let g = largestGroup(of: color, in: b, size: size) else { return false }
        var eyes = 0
        for r in 0 ..< size {
            for c in 0 ..< size where b[r][c] == .empty {
                let p = GoPos(row: r, col: c)
                let ns = [GoPos(row: r - 1, col: c), GoPos(row: r + 1, col: c), GoPos(row: r, col: c - 1), GoPos(row: r, col: c + 1)]
                var ok = true
                for n in ns where inBounds(n, size: size) {
                    if b[n.row][n.col] != color { ok = false; break }
                }
                if ok, neighbors(of: p, size: size).contains(where: { g.stones.contains($0) }) { eyes += 1; if eyes >= 2 { return true } }
            }
        }
        return false
    }
}

extension GoTsumegoGame {
    // Synchronous smart hint using quick MCTS. Budgeted to avoid UI stalls.
    func requestSmartHint(simulationLimit: Int = 10000, timeLimitMs: Int = 250) -> GoPos? {
        guard !isComplete else { return nil }
        let remaining = max(0, maxPlayerMoves - playerMovesMade)
        return GoTsumegoAI.suggestMove(board: board, size: size, movesLeft: remaining, config: TsumegoAIConfig(simulationLimit: simulationLimit, timeLimitMs: timeLimitMs))
    }
}
