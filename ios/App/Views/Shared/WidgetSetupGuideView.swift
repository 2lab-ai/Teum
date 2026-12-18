import SwiftUI

/// How to add a Teum widget to the home screen, step by step. Opened from the home tab and from Settings > Help.
struct WidgetSetupGuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // Header
                    VStack(alignment: .leading, spacing: 8) {
                        Text(NSLocalizedString("widget_setup_title", comment: ""))
                            .font(.title2)
                            .fontWeight(.bold)

                        Text(NSLocalizedString("widget_setup_subtitle", comment: ""))
                            .font(.body)
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal)

                    // Steps
                    VStack(spacing: 20) {
                        WidgetSetupStep(
                            number: 1,
                            title: NSLocalizedString("widget_step1_title", comment: ""),
                            description: NSLocalizedString("widget_step1_description", comment: "")
                        )

                        WidgetSetupStep(
                            number: 2,
                            title: NSLocalizedString("widget_step2_title", comment: ""),
                            description: NSLocalizedString("widget_step2_description", comment: "")
                        )

                        WidgetSetupStep(
                            number: 3,
                            title: NSLocalizedString("widget_step3_title", comment: ""),
                            description: NSLocalizedString("widget_step3_description", comment: "")
                        )

                        WidgetSetupStep(
                            number: 4,
                            title: NSLocalizedString("widget_step4_title", comment: ""),
                            description: NSLocalizedString("widget_step4_description", comment: "")
                        )

                        WidgetSetupStep(
                            number: 5,
                            title: NSLocalizedString("widget_step5_title", comment: ""),
                            description: NSLocalizedString("widget_step5_description", comment: "")
                        )
                    }
                    .padding(.horizontal)

                    // Tips
                    VStack(alignment: .leading, spacing: 12) {
                        Label(NSLocalizedString("widget_tip1", comment: ""), systemImage: "lightbulb.fill")
                            .foregroundColor(.primary)

                        Label(NSLocalizedString("widget_tip2", comment: ""), systemImage: "lightbulb.fill")
                            .foregroundColor(.primary)

                        Label(NSLocalizedString("widget_tip3", comment: ""), systemImage: "lightbulb.fill")
                            .foregroundColor(.primary)
                    }
                    .font(.callout)
                    .padding()
                    .background(Color.primary.opacity(0.1))
                    .cornerRadius(12)
                    .padding(.horizontal)

                    Spacer(minLength: 20)
                }
                .padding(.vertical)
            }
            .navigationTitle(NSLocalizedString("widget_setup_nav_title", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(NSLocalizedString("button_done", comment: "")) {
                        dismiss()
                    }
                }
            }
        }
    }
}

struct WidgetSetupStep: View {
    let number: Int
    let title: String
    let description: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            // Step Number
            ZStack {
                Circle()
                    .fill(Color("textPrimary"))
                    .frame(width: 32, height: 32)

                Text("\(number)")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color("backgroundPrimary"))
            }

            // Content
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)

                Text(description)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()
        }
    }
}
