import TeumApple
import SwiftUI

#if !EXTENSION
    public enum RecordingPhase {
        case idle
        case preparingStart
        case recording
        case finishingEnd
    }

    struct QuickNoteWaveformView: View {
        let recordingPhase: RecordingPhase
        private let audio = AudioRecordingService.shared
        @State private var history: [Float] = []

        var body: some View {
            AudioWaveformView(samples: history)
            .onReceive(audio.$audioLevel) { level in
                guard recordingPhase == .recording, audio.state == .recording, audio.isRecording else { return }
                if history.count >= 180 { history.removeFirst() }
                history.append(level)
            }
        }
    }
#endif
