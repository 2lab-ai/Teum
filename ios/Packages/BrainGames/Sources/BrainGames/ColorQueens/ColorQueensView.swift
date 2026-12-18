import TeumCore
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

public struct ColorQueensView: View {
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var viewModel: ColorQueensViewModel
    @State private var lastTapTime = Date()
    @State private var lastTapPosition: ColorQueensGame.Position?
    private let isChallenge: Bool
    @State private var showHowToPlaySheet = false

    public init(difficulty: ColorQueensGame.Difficulty, isChallenge: Bool = false) {
        _viewModel = StateObject(wrappedValue: ColorQueensViewModel(difficulty: difficulty))
        self.isChallenge = isChallenge
    }

    public init(viewModel: ColorQueensViewModel, isChallenge: Bool = false) {
        _viewModel = StateObject(wrappedValue: viewModel)
        self.isChallenge = isChallenge
    }

    public var body: some View {
        VStack(spacing: 20) {
            // Header
            header

            // Game board
            boardView
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 360)
                .padding(.horizontal)

            // Controls
            if !isChallenge { controlButtons }

            // Validation / Error message
            validationBanner

            Spacer()
        }
        .onAppear { viewModel.startTimer() }
        .onDisappear { viewModel.stopTimer() }
        .alert(NSLocalizedString("brain_games.puzzle_complete", comment: ""), isPresented: $viewModel.isComplete) {
            Button(NSLocalizedString("brain_games.new_game", comment: "")) {
                viewModel.reset()
            }
            Button(NSLocalizedString("button_ok", comment: ""), role: .cancel) {}
        } message: {
            Text(String(format: NSLocalizedString("brain_games.congrats_moves", comment: ""), viewModel.game.moveCount))
        }
        .sheet(isPresented: $showHowToPlaySheet) { howToPlaySheet }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    showHowToPlaySheet = true
                } label: {
                    Image(systemName: "questionmark.circle")
                        .font(.title3)
                }
                .buttonStyle(.plain)

                Text(NSLocalizedString("brain_games.color_queens", comment: ""))
                    .font(.title)
                    .bold()

                Spacer()

                Text(NSLocalizedString(viewModel.difficulty.rawValue, comment: ""))
                    .font(.subheadline)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(Color.blue.opacity(colorScheme == .dark ? 0.35 : 0.2))
                    .cornerRadius(8)

                if !isChallenge {
                    Button {
                        withAnimation { viewModel.newPuzzle() }
                    } label: {
                        Label(NSLocalizedString("brain_games.new", comment: ""), systemImage: "arrow.triangle.2.circlepath.circle")
                    }
                    .buttonStyle(.bordered)
                }
            }

            HStack {
                Label("\(viewModel.game.board.queens.count)/\(viewModel.game.board.size)", systemImage: "crown")

                Spacer()

                if viewModel.game.maxHints > 0, !isChallenge {
                    Label(String(format: NSLocalizedString("brain_games.hints_remaining", comment: ""), viewModel.game.maxHints - viewModel.game.hintsUsed), systemImage: "lightbulb")
                }

                Label(String(format: NSLocalizedString("brain_games.moves_count", comment: ""), viewModel.userMoveCount), systemImage: "arrow.triangle.2.circlepath")

                Label(timeString(viewModel.elapsedSeconds), systemImage: "clock")
            }
            .font(.caption)
            .foregroundColor(.secondary)
        }
        .padding(.horizontal)
    }

    // MARK: - Board View

    private var boardView: some View {
        GeometryReader { geometry in
            let size = viewModel.game.board.size
            let cellSize = geometry.size.width / CGFloat(size)

            ZStack {
                // Background grid with regions
                ForEach(0 ..< size, id: \.self) { row in
                    ForEach(0 ..< size, id: \.self) { col in
                        let position = ColorQueensGame.Position(row: row, col: col)

                        cellView(for: position, cellSize: cellSize)
                            .frame(width: cellSize, height: cellSize)
                            .position(
                                x: CGFloat(col) * cellSize + cellSize / 2,
                                y: CGFloat(row) * cellSize + cellSize / 2
                            )
                    }
                }

                // Region borders (thick lines)
                regionBorders(size: size, cellSize: cellSize)
            }
            // Two-finger tap to place/remove queen at tapped cell
            #if canImport(UIKit)
            .overlay(
                TwoFingerTapCapture { point in
                    let col = min(max(Int(point.x / cellSize), 0), size - 1)
                    let row = min(max(Int(point.y / cellSize), 0), size - 1)
                    let pos = ColorQueensGame.Position(row: row, col: col)
                    viewModel.handleDoubleTap(at: pos)
                }
            )
            #else
            .overlay(Color.clear) // Fallback for platforms without UIKit
            #endif
            // Drag to draw X marks continuously
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        // Only treat as drag when there's noticeable movement
                        if abs(value.translation.width) + abs(value.translation.height) < 2 { return }
                        let col = min(max(Int(value.location.x / cellSize), 0), size - 1)
                        let row = min(max(Int(value.location.y / cellSize), 0), size - 1)
                        let pos = ColorQueensGame.Position(row: row, col: col)
                        viewModel.dragMark(at: pos)
                    }
            )
        }
    }

    private func cellView(for position: ColorQueensGame.Position, cellSize: CGFloat) -> some View {
        ZStack {
            // Background color based on region
            Rectangle()
                .fill(viewModel.cellColor(at: position).opacity(colorScheme == .dark ? 0.5 : 0.3))
                .border(colorScheme == .dark ? Color.white.opacity(0.2) : Color.gray, width: 0.5)

            // Conflict highlight
            if viewModel.isConflicting(position) {
                Rectangle()
                    .fill(Color.red.opacity(colorScheme == .dark ? 0.4 : 0.3))
            }

            // Hint highlight
            if viewModel.hintPosition == position, viewModel.showingHint {
                Rectangle()
                    .fill(Color.green.opacity(colorScheme == .dark ? 0.6 : 0.5))
                    .overlay(
                        Rectangle()
                            .stroke(Color.green, lineWidth: 2)
                    )
            }

            // Cell content
            cellContent(for: position, cellSize: cellSize)
        }
        .onTapGesture {
            handleTap(at: position)
        }
    }

    private func cellContent(for position: ColorQueensGame.Position, cellSize: CGFloat) -> some View {
        Group {
            switch viewModel.game.board.cellState(at: position) {
            case .queen:
                Text("♛")
                    .font(.system(size: max(18, min(40, cellSize * 0.6))))
                    .foregroundColor(queenColor(for: position))
                    .shadow(color: colorScheme == .dark ? .black.opacity(0.6) : .white, radius: 1)

            case .marked:
                Image(systemName: "xmark")
                    .font(.system(size: max(14, min(28, cellSize * 0.45)), weight: .light))
                    .foregroundColor(.red.opacity(0.5))

            case .empty:
                EmptyView()
            }
        }
    }

    private func queenColor(for position: ColorQueensGame.Position) -> Color {
        // Use black queen on light cells, white queen on dark cells for contrast
        let regionId = viewModel.game.board.regionColor(at: position)
        let isLightRegion = [3, 6, 8].contains(regionId) // Yellow, Beige, Peach

        if viewModel.game.board.prePlaced.contains(position) {
            return isLightRegion ? .blue : .blue.opacity(0.8)
        } else {
            return isLightRegion ? .black : .white
        }
    }

    private func regionBorders(size: Int, cellSize: CGFloat) -> some View {
        Path { path in
            // Draw thick borders between different regions
            for row in 0 ..< size {
                for col in 0 ..< size {
                    let currentRegion = viewModel.game.board.regions[row][col]

                    // Check right border
                    if col < size - 1 {
                        let rightRegion = viewModel.game.board.regions[row][col + 1]
                        if currentRegion != rightRegion {
                            path.move(to: CGPoint(x: CGFloat(col + 1) * cellSize, y: CGFloat(row) * cellSize))
                            path.addLine(to: CGPoint(x: CGFloat(col + 1) * cellSize, y: CGFloat(row + 1) * cellSize))
                        }
                    }

                    // Check bottom border
                    if row < size - 1 {
                        let bottomRegion = viewModel.game.board.regions[row + 1][col]
                        if currentRegion != bottomRegion {
                            path.move(to: CGPoint(x: CGFloat(col) * cellSize, y: CGFloat(row + 1) * cellSize))
                            path.addLine(to: CGPoint(x: CGFloat(col + 1) * cellSize, y: CGFloat(row + 1) * cellSize))
                        }
                    }
                }
            }
        }
        .stroke(colorScheme == .dark ? Color.white.opacity(0.7) : Color.black, lineWidth: 2)
    }

    // MARK: - Controls

    private var controlButtons: some View {
        HStack(spacing: 20) {
            Button(action: viewModel.undo) {
                Label(NSLocalizedString("brain_games.undo", comment: ""), systemImage: "arrow.uturn.backward")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(!viewModel.canUndo)

            if viewModel.game.maxHints > 0 {
                Button(action: viewModel.requestHint) {
                    Label(NSLocalizedString("brain_games.hint", comment: ""), systemImage: "lightbulb")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.game.hintsUsed >= viewModel.game.maxHints)
            }

            Button(action: viewModel.reset) {
                Label(NSLocalizedString("brain_games.reset", comment: ""), systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal)
    }

    // MARK: - Validation banner and How-To-Play sheet

    private var validationBanner: some View {
        Group {
            if let message = viewModel.validationResult?.message, !message.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
                    Text(message).font(.caption).foregroundColor(.primary)
                }
                .padding(8)
                .frame(maxWidth: 360)
                .background(Color.orange.opacity(colorScheme == .dark ? 0.2 : 0.12))
                .cornerRadius(8)
            }
        }
    }

    private var howToPlaySheet: some View {
        NavigationView {
            List {
                Section(header: Text(NSLocalizedString("brain_games.how_to_play", comment: ""))) {
                    Label(NSLocalizedString("brain_games.howto.goal", comment: ""), systemImage: "1.circle")
                    Label(NSLocalizedString("brain_games.howto.taps", comment: ""), systemImage: "2.circle")
                    Label(NSLocalizedString("brain_games.howto.no_touch", comment: ""), systemImage: "3.circle")
                    Label(NSLocalizedString("brain_games.howto.diagonal", comment: ""), systemImage: "4.circle")
                    Label(NSLocalizedString("brain_games.howto.drag_marks", comment: ""), systemImage: "hand.draw")
                    Label(NSLocalizedString("brain_games.howto.two_finger_queen", comment: ""), systemImage: "hand.tap")
                    if !viewModel.game.board.prePlaced.isEmpty {
                        Label(NSLocalizedString("brain_games.howto.preplaced", comment: ""), systemImage: "info.circle")
                            .foregroundColor(.blue)
                    }
                }
            }
            .navigationTitle(Text(NSLocalizedString("brain_games.how_to_play", comment: "")))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(NSLocalizedString("button_ok", comment: "")) { showHowToPlaySheet = false } } }
        }
    }

    // MARK: - Interaction Handling

    private func handleTap(at position: ColorQueensGame.Position) {
        let now = Date()
        let timeSinceLastTap = now.timeIntervalSince(lastTapTime)

        if timeSinceLastTap < 0.3, lastTapPosition == position {
            // Double tap
            viewModel.handleDoubleTap(at: position)
            lastTapPosition = nil
        } else {
            // Single tap
            viewModel.handleTap(at: position)
            lastTapPosition = position
        }

        lastTapTime = now
    }

    private func timeString(_ seconds: Int) -> String {
        let m = seconds / 60, s = seconds % 60
        return String(format: "%02d:%02d", m, s)
    }
}

// MARK: - Two-finger tap capture (UIKit bridge)

#if canImport(UIKit)
private struct TwoFingerTapCapture: UIViewRepresentable {
    typealias UIViewType = UIView
    let onTap: (CGPoint) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        let recognizer = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        recognizer.numberOfTouchesRequired = 2
        recognizer.numberOfTapsRequired = 1
        view.addGestureRecognizer(recognizer)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onTap: onTap) }

    @MainActor
    final class Coordinator: NSObject {
        let onTap: (CGPoint) -> Void
        init(onTap: @escaping (CGPoint) -> Void) { self.onTap = onTap }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            let point = recognizer.location(in: recognizer.view)
            onTap(point)
        }
    }
}
#endif
