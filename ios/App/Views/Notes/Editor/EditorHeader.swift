import SwiftUI

/// Header component showing date and character count
struct EditorHeader: View {
    let date: Date
    let characterCount: Int

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    var body: some View {
        HStack {
            Text(formattedDate)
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
