import Foundation
import SwiftUI

// MARK: - Array Extension

extension Array {
    /// Safe subscript that returns nil if index is out of bounds
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Delete/Action Toast View

struct DeleteToastView: View {
    var message: String = NSLocalizedString("notes_deleted", comment: "")
    var actionTitle: String = NSLocalizedString("notes_undo", comment: "")
    let onUndo: () -> Void

    var body: some View {
        HStack {
            Text(message)
                .foregroundColor(.white)
                .font(.system(size: DS.Toast.actionFontSize, weight: .medium))

            Spacer()

            Button(action: onUndo) {
                Text(actionTitle)
                    .foregroundColor(.white)
                    .font(.system(size: DS.Toast.actionFontSize, weight: .semibold))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, DS.Toast.actionVerticalPadding)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(DS.Toast.actionBackground)
        )
        .padding(.horizontal, DS.Toast.horizontalPadding)
        .padding(.bottom, DS.Toast.actionBottomOffset)
    }
}

// MARK: - Date Formatter

let dateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale.current
    formatter.dateStyle = .long
    return formatter
}()
