//
//  ThemePreviewView.swift
//  App
//
//  Theme preview helper for testing semantic colors
//

import SwiftUI

struct ThemePreviewView: View {
    @Environment(\.colorScheme) var colorScheme
    @State private var selectedScheme: ColorScheme = .light

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 24) {
                    // Color Scheme Picker
                    Picker("Color Scheme", selection: $selectedScheme) {
                        Text("Light").tag(ColorScheme.light)
                        Text("Dark").tag(ColorScheme.dark)
                        Text("System").tag(colorScheme)
                    }
                    .pickerStyle(SegmentedPickerStyle())
                    .padding()

                    // Background Colors Section
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Background Colors")
                            .font(.headline)
                            .foregroundColor(Color("textPrimary"))
                            .padding(.horizontal)

                        ColorRow(
                            name: "backgroundPrimary",
                            description: "Main background",
                            color: Color("backgroundPrimary")
                        )

                        ColorRow(
                            name: "backgroundSecondary",
                            description: "Secondary background",
                            color: Color("backgroundSecondary")
                        )
                    }

                    Divider()

                    // Text Colors Section
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Text Colors")
                            .font(.headline)
                            .foregroundColor(Color("textPrimary"))
                            .padding(.horizontal)

                        ColorRow(
                            name: "textPrimary",
                            description: "Primary text",
                            color: Color("textPrimary"),
                            showOnBackground: true
                        )

                        ColorRow(
                            name: "textSecondary",
                            description: "Secondary text",
                            color: Color("textSecondary"),
                            showOnBackground: true
                        )
                    }

                    Divider()

                    // Additional Colors Section
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Additional Colors")
                            .font(.headline)
                            .foregroundColor(Color("textPrimary"))
                            .padding(.horizontal)

                        ColorRow(
                            name: "surfaceColor",
                            description: "Surface elements",
                            color: Color("surfaceColor")
                        )

                        ColorRow(
                            name: "borderColor",
                            description: "Borders and dividers",
                            color: Color("borderColor")
                        )
                    }

                    Divider()

                    // Live Preview Section
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Live Preview")
                            .font(.headline)
                            .foregroundColor(Color("textPrimary"))
                            .padding(.horizontal)

                        SampleCardView()
                            .padding()
                    }

                    // Theme Test Button
                    Button(action: testThemeChange) {
                        Label("Test Theme Change", systemImage: "moon.circle.fill")
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.accentColor)
                            .foregroundColor(.white)
                            .cornerRadius(8)
                    }
                    .padding()
                }
            }
            .background(Color("backgroundPrimary"))
            .navigationTitle("Theme Preview")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(selectedScheme == colorScheme ? nil : selectedScheme)
    }

    func testThemeChange() {
        withAnimation(.easeInOut(duration: 0.3)) {
            selectedScheme = selectedScheme == .light ? .dark : .light
        }
    }
}

// MARK: - Supporting Views

struct ColorRow: View {
    let name: String
    let description: String
    let color: Color
    var showOnBackground: Bool = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(name)
                    .font(.system(.body, design: .monospaced))
                    .foregroundColor(Color("textPrimary"))

                Text(description)
                    .font(.caption)
                    .foregroundColor(Color("textSecondary"))
            }

            Spacer()

            if showOnBackground {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color("backgroundPrimary"))
                        .frame(width: 60, height: 40)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color("borderColor"), lineWidth: 1)
                        )

                    Text("Aa")
                        .foregroundColor(color)
                        .font(.headline)
                }
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .fill(color)
                    .frame(width: 60, height: 40)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color("borderColor"), lineWidth: 1)
                    )
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color("surfaceColor"))
    }
}

struct SampleCardView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "star.fill")
                    .foregroundColor(.accentColor)

                Text("Sample Card")
                    .font(.headline)
                    .foregroundColor(Color("textPrimary"))

                Spacer()

                Text("Today")
                    .font(.caption)
                    .foregroundColor(Color("textSecondary"))
            }

            Text("This is a sample card demonstrating how the theme colors work together in a real component.")
                .font(.body)
                .foregroundColor(Color("textPrimary"))
                .fixedSize(horizontal: false, vertical: true)

            Divider()
                .background(Color("borderColor"))

            HStack {
                Button("Action") {
                    // Action
                }
                .font(.caption)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.accentColor)
                .foregroundColor(.white)
                .cornerRadius(4)

                Spacer()

                HStack(spacing: 4) {
                    Image(systemName: "heart")
                    Text("42")
                }
                .font(.caption)
                .foregroundColor(Color("textSecondary"))
            }
        }
        .padding()
        .background(Color("surfaceColor"))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color("borderColor"), lineWidth: 1)
        )
    }
}

// MARK: - Preview

struct ThemePreviewView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            ThemePreviewView()
                .preferredColorScheme(.light)
                .previewDisplayName("Light Mode")

            ThemePreviewView()
                .preferredColorScheme(.dark)
                .previewDisplayName("Dark Mode")
        }
    }
}
