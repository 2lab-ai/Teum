import TeumApple
import TeumCore
import SwiftUI
#if !EXTENSION
#endif

struct TranscriptionStatusComponent: View {
    let status: TranscriptionStatus
    #if !EXTENSION
        @EnvironmentObject var languageManager: LanguageManager
    #endif

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: statusIcon)
                .font(.caption)

            Text(statusText)
                .font(.caption)
        }
        .foregroundColor(statusColor)
    }

    private var statusIcon: String {
        switch status {
        case .pending:
            "clock"
        case .processing:
            "waveform"
        case .completed:
            "checkmark.circle"
        case .failed:
            "exclamationmark.triangle"
        }
    }

    private var statusText: String {
        switch status {
        case .pending:
            #if !EXTENSION
                NSLocalizedString("transcription_pending", comment: "")
            #else
                NSLocalizedString("transcription_pending", comment: "")
            #endif
        case .processing:
            #if !EXTENSION
                NSLocalizedString("transcription_processing", comment: "")
            #else
                NSLocalizedString("transcription_processing", comment: "")
            #endif
        case .completed:
            #if !EXTENSION
                NSLocalizedString("transcription_completed", comment: "")
            #else
                NSLocalizedString("transcription_completed", comment: "")
            #endif
        case .failed:
            #if !EXTENSION
                NSLocalizedString("transcription_failed", comment: "")
            #else
                NSLocalizedString("transcription_failed", comment: "")
            #endif
        }
    }

    private var statusColor: Color {
        switch status {
        case .pending, .processing:
            .secondary
        case .completed:
            .primary
        case .failed:
            .primary
        }
    }
}
