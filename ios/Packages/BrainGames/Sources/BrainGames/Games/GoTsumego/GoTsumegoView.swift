import TeumCore
import SwiftUI

public struct GoTsumegoView: View {
    @StateObject private var vm: GoTsumegoViewModel
    private let isPreview: Bool
    private let isChallenge: Bool
    private let onDismiss: (() -> Void)?
    private let onStateChange: ((GoTsumegoGame.Snapshot) -> Void)?
    private let difficultyForSnapshot: MiniGame.Difficulty?

    public init(difficulty: MiniGame.Difficulty = .medium, isPreview: Bool = false, isChallenge: Bool = false, onComplete: ((Int) -> Void)? = nil, onDismiss: (() -> Void)? = nil, onStateChange: ((GoTsumegoGame.Snapshot) -> Void)? = nil) {
        _vm = StateObject(wrappedValue: GoTsumegoViewModel(difficulty: difficulty, onComplete: onComplete))
        self.isPreview = isPreview
        self.isChallenge = isChallenge
        self.onDismiss = onDismiss
        self.onStateChange = onStateChange
        difficultyForSnapshot = difficulty
    }

    init(viewModel: GoTsumegoViewModel, isPreview: Bool = false, isChallenge: Bool = false, onDismiss: (() -> Void)? = nil, onStateChange: ((GoTsumegoGame.Snapshot) -> Void)? = nil, difficulty: MiniGame.Difficulty? = nil) {
        _vm = StateObject(wrappedValue: viewModel)
        self.isPreview = isPreview
        self.isChallenge = isChallenge
        self.onDismiss = onDismiss
        self.onStateChange = onStateChange
        difficultyForSnapshot = difficulty
    }

    public var body: some View {
        VStack(spacing: 16) {
            header
            board
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 360)
            controls
            status
        }
        .padding()
        .onAppear {
            vm.start()
            reportState()
        }
        .onChange(of: vm.game.playerMovesMade) { _, _ in reportState() }
        .onChange(of: vm.game.hintsAvailable) { _, _ in reportState() }
    }

    /// Hands the unfinished board to `onStateChange`. A finished game is not reported, so it is
    /// never restored as the next challenge.
    private func reportState() {
        guard !vm.game.isComplete, let onStateChange, let diff = difficultyForSnapshot else { return }
        onStateChange(vm.game.snapshot(currentDifficulty: diff))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(NSLocalizedString("brain_games.go_tsumego", comment: "")).font(.title2).fontWeight(.semibold)
                Spacer()
                if !isPreview, !isChallenge {
                    Button(action: { onDismiss?() }) {
                        Image(systemName: "xmark.circle").font(.title2).foregroundColor(.secondary)
                    }
                }
            }
            HStack(spacing: 14) {
                Label(NSLocalizedString("brain_games.tsumego.player_black", comment: ""), systemImage: "circle.fill").foregroundColor(.primary)
                Label(NSLocalizedString("brain_games.tsumego.ai_white", comment: ""), systemImage: "circle").foregroundColor(.secondary)
                Label(String(format: NSLocalizedString("brain_games.tsumego.moves_remaining", comment: ""), max(0, vm.game.maxPlayerMoves - vm.game.playerMovesMade)), systemImage: "number.square")
            }
            .font(.caption)
            .foregroundColor(.secondary)
        }
    }

    private var board: some View {
        GeometryReader { geo in
            let n = vm.game.size
            let cell = geo.size.width / CGFloat(max(1, n))
            ZStack {
                gridLines(n: n, cell: cell, size: geo.size)
                stonesLayer(n: n, cell: cell)
                hintLayer(cell: cell)
                tapOverlay(n: n, cell: cell)
            }
            .background(Color.yellow.opacity(0.08))
            .cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.2), lineWidth: 1))
        }
    }

    @ViewBuilder
    private func gridLines(n: Int, cell: CGFloat, size: CGSize) -> some View {
        ForEach(0 ..< n, id: \.self) { i in
            Path { p in
                p.move(to: CGPoint(x: cell / 2, y: cell / 2 + CGFloat(i) * cell))
                p.addLine(to: CGPoint(x: size.width - cell / 2, y: cell / 2 + CGFloat(i) * cell))
            }.stroke(Color.gray.opacity(0.4), lineWidth: 1)
            Path { p in
                p.move(to: CGPoint(x: cell / 2 + CGFloat(i) * cell, y: cell / 2))
                p.addLine(to: CGPoint(x: cell / 2 + CGFloat(i) * cell, y: size.height - cell / 2))
            }.stroke(Color.gray.opacity(0.4), lineWidth: 1)
        }
    }

    @ViewBuilder
    private func stonesLayer(n: Int, cell: CGFloat) -> some View {
        ForEach(0 ..< n, id: \.self) { r in
            ForEach(0 ..< n, id: \.self) { c in
                let stone = vm.game.board[r][c]
                if stone != .empty {
                    Circle()
                        .fill(stone == .black ? Color.black : Color.white)
                        .overlay(Circle().stroke(Color.black.opacity(0.6), lineWidth: 1))
                        .frame(width: cell * 0.8, height: cell * 0.8)
                        .position(x: CGFloat(c) * cell + cell / 2, y: CGFloat(r) * cell + cell / 2)
                        .shadow(radius: stone == .white ? 1 : 0)
                        .accessibilityLabel(Text(String(format: NSLocalizedString("brain_games.tsumego.stone_at", comment: ""), stone == .black ? NSLocalizedString("brain_games.tsumego.black", comment: "") : NSLocalizedString("brain_games.tsumego.white", comment: ""), r + 1, c + 1)))
                }
            }
        }
    }

    @ViewBuilder
    private func hintLayer(cell: CGFloat) -> some View {
        if let hint = vm.hintPos, vm.showingHint {
            Circle()
                .stroke(Color.blue, style: StrokeStyle(lineWidth: 2, dash: [6, 3]))
                .frame(width: cell * 0.9, height: cell * 0.9)
                .position(x: CGFloat(hint.col) * cell + cell / 2, y: CGFloat(hint.row) * cell + cell / 2)
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private func tapOverlay(n: Int, cell: CGFloat) -> some View {
        ForEach(0 ..< n, id: \.self) { r in
            ForEach(0 ..< n, id: \.self) { c in
                Rectangle()
                    .fill(Color.clear)
                    .contentShape(Rectangle())
                    .frame(width: cell, height: cell)
                    .position(x: CGFloat(c) * cell + cell / 2, y: CGFloat(r) * cell + cell / 2)
                    .onTapGesture { vm.tap(row: r, col: c) }
                    .accessibilityLabel(Text(String(format: NSLocalizedString("brain_games.tsumego.cell", comment: ""), r + 1, c + 1)))
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            if !isChallenge {
                Button(action: vm.undo) { Label(NSLocalizedString("brain_games.undo", comment: ""), systemImage: "arrow.uturn.backward") }
                    .buttonStyle(.bordered)
                Button(action: vm.requestHint) {
                    Label(String(format: NSLocalizedString("brain_games.hint_count", comment: ""), vm.game.hintsAvailable), systemImage: "lightbulb")
                }
                .buttonStyle(.bordered)
                .disabled(vm.game.hintsAvailable == 0)
                Button(action: vm.reset) { Label(NSLocalizedString("brain_games.reset", comment: ""), systemImage: "arrow.counterclockwise") }
                    .buttonStyle(.bordered)
            } else if vm.game.isComplete, !vm.game.didPlayerSurvive {
                // In a challenge a lost game must be played again.
                Button(action: vm.reset) { Label(NSLocalizedString("brain_games.reset", comment: ""), systemImage: "arrow.counterclockwise") }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private var status: some View {
        VStack(spacing: 6) {
            if !vm.infoMessage.isEmpty {
                Text(vm.infoMessage).font(.caption).foregroundColor(.orange)
            }
            if vm.game.isComplete {
                if vm.game.didPlayerSurvive {
                    Text(NSLocalizedString("brain_games.tsumego.alive", comment: "")).foregroundColor(.green)
                } else {
                    Text(NSLocalizedString("brain_games.tsumego.dead", comment: "")).foregroundColor(.red)
                }
            }
        }.font(.subheadline)
    }
}

#Preview("Go Tsumego - Medium") {
    GoTsumegoView(difficulty: .medium, isPreview: true)
}
