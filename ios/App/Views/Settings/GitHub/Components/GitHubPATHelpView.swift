#if os(iOS) && !EXTENSION
    import SwiftUI

    struct GitHubPATHelpView: View {
        @Environment(\.dismiss) private var dismiss
        @State private var showingSafari = false

        let steps = [
            ("Go to GitHub Settings", "Open github.com and click your profile → Settings"),
            ("Developer Settings", "Scroll down and click 'Developer settings'"),
            ("Personal Access Tokens", "Click 'Personal access tokens' → 'Tokens (classic)'"),
            ("Generate New Token", "Click 'Generate new token (classic)'"),
            ("Configure Token", "Name it 'Mono Backup', select 'repo' scope, set expiration"),
            ("Copy Token", "Copy the generated token (starts with ghp_)"),
        ]

        var body: some View {
            NavigationView {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("How to Create a Personal Access Token")
                            .font(.title2)
                            .fontWeight(.bold)
                            .padding(.horizontal)

                        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                            HStack(alignment: .top, spacing: 12) {
                                Text("\(index + 1)")
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.white)
                                    .frame(width: 24, height: 24)
                                    .background(Color.accentColor)
                                    .clipShape(Circle())

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(step.0)
                                        .fontWeight(.semibold)
                                    Text(step.1)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }

                                Spacer()
                            }
                            .padding(.horizontal)
                        }

                        Link(destination: URL(string: "https://github.com/settings/tokens/new")!) {
                            HStack {
                                Image(systemName: "safari")
                                Text("Open GitHub Token Settings")
                            }
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.accentColor)
                            .foregroundColor(.white)
                            .cornerRadius(8)
                        }
                        .padding(.horizontal)
                        .padding(.top)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Required Permissions")
                                .font(.footnote)
                                .fontWeight(.semibold)
                            Text("• repo (Full control of private repositories)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding()
                        .background(Color.orange.opacity(0.1))
                        .cornerRadius(8)
                        .padding(.horizontal)

                        Spacer(minLength: 20)
                    }
                    .padding(.top)
                }
                .navigationBarItems(trailing: Button("Done") { dismiss() })
            }
        }
    }
#endif
