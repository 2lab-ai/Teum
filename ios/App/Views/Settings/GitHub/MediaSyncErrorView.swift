#if os(iOS) && !EXTENSION
    import SwiftUI
    import TeumApple

    /// View to display media sync error details
    struct MediaSyncErrorView: View {
        let error: MediaSyncFailure
        @State private var showingDetails = false

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                // Main error banner
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                        .font(.title3)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Media Sync Issue")
                            .font(.headline)

                        Text(error.userFriendlyDescription)
                            .font(.caption)
                            .foregroundColor(.secondary)

                        if error.successRate < 100 {
                            HStack(spacing: 4) {
                                Text("\(Int(error.successRate))% synced")
                                    .font(.caption2)
                                    .foregroundColor(.green)

                                Text("•")
                                    .foregroundColor(.secondary)

                                Text("\(error.failedCount) failed")
                                    .font(.caption2)
                                    .foregroundColor(.orange)
                            }
                        }
                    }

                    Spacer()

                    Button {
                        showingDetails.toggle()
                    } label: {
                        Image(systemName: showingDetails ? "chevron.up" : "chevron.down")
                            .foregroundColor(.secondary)
                            .font(.caption)
                    }
                }
                .padding()
                .background(Color.orange.opacity(0.1))
                .cornerRadius(10)

                // Detailed error information
                if showingDetails {
                    VStack(alignment: .leading, spacing: 8) {
                        // Error type indicator
                        if error.isNetworkError {
                            Label("Network connection issue", systemImage: "wifi.exclamationmark")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        } else if error.isStorageError {
                            Label("Storage space issue", systemImage: "externaldrive.badge.exclamationmark")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        // Failed files list
                        if !error.failedFiles.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Failed Files:")
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.secondary)

                                ForEach(Array(error.failedFiles.prefix(5).enumerated()), id: \.offset) { _, fileName in
                                    HStack {
                                        Image(systemName: "doc.badge.x")
                                            .font(.caption2)
                                            .foregroundColor(.orange)

                                        Text(fileName)
                                            .font(.caption2)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                }

                                if error.failedFiles.count > 5 {
                                    Text("and \(error.failedFiles.count - 5) more...")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                            }
                            .padding(.horizontal)
                        }

                        // Retry suggestion
                        Text("Files will be retried in the next sync")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .italic()
                            .padding(.top, 4)
                    }
                    .padding(.horizontal)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: showingDetails)
        }
    }

    /// Inline media sync warning for status views
    struct MediaSyncWarningBadge: View {
        let failedCount: Int

        var body: some View {
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption2)

                Text("\(failedCount) media failed")
                    .font(.caption2)
            }
            .foregroundColor(.orange)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.orange.opacity(0.15))
            .cornerRadius(6)
        }
    }

    /// Toast-style notification for media sync errors
    struct MediaSyncErrorToast: View {
        let error: MediaSyncFailure
        @Binding var isShowing: Bool

        var body: some View {
            VStack {
                Spacer()

                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Media Sync Issue")
                            .font(.caption)
                            .fontWeight(.semibold)

                        Text(error.userFriendlyDescription)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    Button {
                        withAnimation {
                            isShowing = false
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                            .font(.body)
                    }
                }
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(UIColor.systemBackground))
                        .shadow(color: .black.opacity(0.1), radius: 10, x: 0, y: 5)
                )
                .padding()
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .onAppear {
                // Auto-dismiss after 5 seconds
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                    withAnimation {
                        isShowing = false
                    }
                }
            }
        }
    }

#endif // os(iOS) && !EXTENSION
