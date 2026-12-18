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
                .font(.headline)
                .foregroundColor(.secondary)

            Spacer()

            Text("\(characterCount) characters")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding()
    }
}
