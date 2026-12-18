import BrainGames
import SwiftUI
import TeumCore

/// The mini-game a Talk Alarm asks for before recording (`.prd/01-spec.md` D4). It cannot be
/// dismissed; solving it calls `onSolved`, which starts the recording.
struct TalkAlarmChallengeView: View {
    let game: MiniGame
    let onSolved: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Text(NSLocalizedString("talk_alarm.challenge_title", comment: ""))
                .font(.title2)
                .fontWeight(.semibold)
                .padding(.top, 12)

            switch game.kind {
            case .multiplication:
                MultiplicationChallenge(difficulty: game.difficulty, onSolved: onSolved)
            case .colorQueens:
                ColorQueensChallenge(difficulty: game.difficulty, onSolved: onSolved)
            case .goTsumego:
                GoTsumegoChallenge(difficulty: game.difficulty, onSolved: onSolved)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal)
        .background(Color(.systemBackground).ignoresSafeArea())
        .interactiveDismissDisabled(true)
    }
}

// MARK: - Multiplication

private struct MultiplicationChallenge: View {
    let difficulty: MiniGame.Difficulty
    let onSolved: () -> Void
    @State private var game: MultiplicationGame
    @State private var answer = ""
    @State private var wasWrong = false
    @FocusState private var isFocused: Bool

    init(difficulty: MiniGame.Difficulty, onSolved: @escaping () -> Void) {
        self.difficulty = difficulty
        self.onSolved = onSolved
        _game = State(initialValue: MultiplicationGame(difficulty: difficulty))
    }

    var body: some View {
        VStack(spacing: 20) {
            Text(game.question)
                .font(.system(size: 40, weight: .medium, design: .rounded))

            TextField("", text: $answer)
                .keyboardType(.numberPad)
                .font(.system(size: 28))
                .multilineTextAlignment(.center)
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .submitLabel(.done)
                .onSubmit(check)

            if wasWrong {
                Label(NSLocalizedString("talk_alarm.challenge_wrong", comment: ""), systemImage: "xmark.circle.fill")
                    .foregroundColor(.red)
            }

            Button(action: check) {
                Text(NSLocalizedString("button_ok", comment: ""))
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(answer.isEmpty ? Color.gray.opacity(0.3) : Color.accentColor)
                    .foregroundColor(.white)
                    .cornerRadius(12)
            }
            .disabled(answer.isEmpty)
        }
        .onAppear { isFocused = true }
    }

    private func check() {
        guard !answer.isEmpty else { return }
        if game.isCorrect(answer) {
            onSolved()
        } else {
            wasWrong = true
            answer = ""
            isFocused = true
        }
    }
}

// MARK: - Color Queens

private struct ColorQueensChallenge: View {
    let difficulty: MiniGame.Difficulty
    let onSolved: () -> Void
    @State private var viewModel: ColorQueensViewModel?

    var body: some View {
        Group {
            if let viewModel {
                // The view model is an ObservableObject held in @State, so this view does not
                // re-render on its changes: listen to the publisher, not `onChange`.
                ColorQueensView(viewModel: viewModel, isChallenge: true)
                    .onReceive(viewModel.$isComplete) { isComplete in
                        if isComplete { onSolved() }
                    }
            } else {
                ProgressView()
            }
        }
        .task(priority: .userInitiated) {
            guard viewModel == nil else { return }
            let level: ColorQueensGame.Difficulty = switch difficulty {
            case .easy: .easy
            case .medium: .medium
            case .hard: .hard
            }
            viewModel = ColorQueensViewModel(game: ColorQueensGame(difficulty: level), difficulty: level)
        }
    }
}

// MARK: - Go tsumego

/// Keeps an unfinished tsumego across app restarts, so closing the app does not skip the alarm's game.
private struct GoTsumegoChallenge: View {
    let difficulty: MiniGame.Difficulty
    let onSolved: () -> Void
    @State private var restored = Self.loadSnapshot()

    private static let snapshotKey = "TalkAlarm.TsumegoChallengeSnapshot"

    var body: some View {
        if let restored {
            GoTsumegoViewRestored(snapshot: restored, difficulty: difficulty) {
                Self.clearSnapshot()
                onSolved()
            }
        } else {
            GoTsumegoView(
                difficulty: difficulty,
                isPreview: false,
                isChallenge: true,
                onComplete: { _ in
                    Self.clearSnapshot()
                    onSolved()
                },
                onDismiss: {},
                onStateChange: { snapshot in
                    if let data = try? JSONEncoder().encode(snapshot) {
                        UserDefaults.standard.set(data, forKey: Self.snapshotKey)
                    }
                }
            )
        }
    }

    private static func loadSnapshot() -> GoTsumegoGame.Snapshot? {
        guard let data = UserDefaults.standard.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(GoTsumegoGame.Snapshot.self, from: data)
    }

    private static func clearSnapshot() {
        UserDefaults.standard.removeObject(forKey: snapshotKey)
    }
}
