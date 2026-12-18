#if os(iOS) && !EXTENSION
    import SwiftUI

    // MARK: - Seed Header View

    struct SeedHeaderView: View {
        var body: some View {
            VStack(spacing: 12) {
                Image(systemName: "key.icloud.fill")
                    .font(.system(size: 60))
                    .foregroundColor(.accentColor)
                    .symbolEffect(.pulse.byLayer)

                Text("Your Recovery Phrase")
                    .font(.title)
                    .fontWeight(.bold)

                Text("Write down these 20 words in order. You'll need them to restore your notes on a new device.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                    .padding(.horizontal)
            }
            .padding(.top, 20)
        }
    }

    // MARK: - Seed Warning View

    struct SeedWarningView: View {
        var body: some View {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundColor(.orange)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Critical Security Information")
                        .fontWeight(.semibold)
                        .foregroundColor(.orange)

                    Text("Never share this recovery phrase with anyone. Store it in a secure location offline.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding()
            .background(Color.orange.opacity(0.1))
            .cornerRadius(12)
            .padding(.horizontal)
        }
    }

    // MARK: - Seed All Words View

    struct SeedAllWordsView: View {
        let seedWords: [String]

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(seedWords.enumerated()), id: \.offset) { index, word in
                    HStack(spacing: 16) {
                        Text("\(index + 1)")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundColor(.secondary)
                            .frame(width: 24, alignment: .trailing)

                        Text(word)
                            .font(.system(.body, design: .monospaced))
                            .fontWeight(.medium)

                        Spacer()
                    }
                }
            }
            .padding()
            .background(Color(.systemGray6))
            .cornerRadius(12)
            .padding(.horizontal)
        }
    }

    // MARK: - Seed Single Word View

    struct SeedSingleWordView: View {
        let seedWords: [String]
        @Binding var currentWordIndex: Int
        @Binding var showingAllWords: Bool

        var body: some View {
            VStack(spacing: 16) {
                // Progress indicator
                HStack(spacing: 4) {
                    ForEach(0 ..< seedWords.count, id: \.self) { index in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(index <= currentWordIndex ? Color.accentColor : Color.gray.opacity(0.3))
                            .frame(height: 4)
                    }
                }
                .frame(maxWidth: 200)

                // Current word display
                VStack(spacing: 8) {
                    Text("Word \(currentWordIndex + 1) of \(seedWords.count)")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Text(seedWords.isEmpty ? "" : seedWords[currentWordIndex])
                        .font(.system(size: 32, weight: .bold, design: .monospaced))
                        .foregroundColor(.primary)
                        .frame(minHeight: 40)
                }
                .padding(.vertical, 40)
                .frame(maxWidth: .infinity)
                .background(Color(.systemGray6))
                .cornerRadius(12)

                // Navigation buttons
                HStack(spacing: 20) {
                    Button(action: {
                        if currentWordIndex > 0 {
                            currentWordIndex -= 1
                        }
                    }) {
                        HStack {
                            Image(systemName: "chevron.left")
                            Text("Previous")
                        }
                        .font(.footnote)
                        .foregroundColor(currentWordIndex > 0 ? .accentColor : .gray)
                    }
                    .disabled(currentWordIndex == 0)

                    Spacer()

                    Button(action: {
                        showingAllWords = true
                    }) {
                        Text("Show All")
                            .font(.footnote)
                            .foregroundColor(.accentColor)
                    }

                    Spacer()

                    Button(action: {
                        if currentWordIndex < seedWords.count - 1 {
                            currentWordIndex += 1
                        }
                    }) {
                        HStack {
                            Text("Next")
                            Image(systemName: "chevron.right")
                        }
                        .font(.footnote)
                        .foregroundColor(currentWordIndex < seedWords.count - 1 ? .accentColor : .gray)
                    }
                    .disabled(currentWordIndex >= seedWords.count - 1)
                }
                .padding(.horizontal, 40)
            }
            .padding(.horizontal)
        }
    }

    // MARK: - Seed Info View

    struct SeedInfoView: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Label("This phrase is your only way to recover notes", systemImage: "key.fill")
                    .font(.caption)
                Label("Store it securely offline (paper, password manager)", systemImage: "lock.doc.fill")
                    .font(.caption)
                Label("Mono support cannot recover lost phrases", systemImage: "xmark.shield.fill")
                    .font(.caption)
            }
            .foregroundColor(.secondary)
            .padding()
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(8)
            .padding(.horizontal)
        }
    }
#endif
