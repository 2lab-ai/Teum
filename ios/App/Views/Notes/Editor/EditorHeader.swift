import SwiftUI

/// Header component showing date and character count
struct EditorHeader: View {
    let date: Date
    let characterCount: Int

    var body: some View {
        HStack {
            Text(date, format: Date.FormatStyle(date: .abbreviated, time: .shortened))
                .font(.subheadline.weight(.medium))
                .foregroundColor(.secondary)

            Spacer()

            Label(characterCount.formatted(), systemImage: "textformat")
                .accessibilityLabel(Text("search_character_count"))
                .accessibilityValue(Text(characterCount.formatted()))
                .font(.caption.monospacedDigit())
                .foregroundColor(.secondary)
        }
        .padding()
    }
}
