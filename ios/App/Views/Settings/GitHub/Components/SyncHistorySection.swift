#if os(iOS) && !EXTENSION
    import TeumApple
    import SwiftUI

    struct SyncHistorySection: View {
        @EnvironmentObject private var syncService: GitHubSyncService

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text("Sync History")
                    .font(.headline)

                if syncService.syncHistory.isEmpty {
                    emptySyncHistory
                } else {
                    syncHistoryList
                }
            }
        }

        @ViewBuilder
        private var emptySyncHistory: some View {
            VStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.largeTitle)
                    .foregroundColor(.secondary)
                Text("No sync history yet")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        }

        @ViewBuilder
        private var syncHistoryList: some View {
            VStack(spacing: 8) {
                ForEach(Array(syncService.syncHistory.prefix(5).enumerated()), id: \.offset) { _, entry in
                    SyncHistoryRow(entry: entry)
                }
            }
            .padding()
            .background(Color(.systemGray6))
            .cornerRadius(12)
        }
    }

    struct SyncHistoryRow: View {
        let entry: DetailedSyncHistoryEntry

        var body: some View {
            HStack {
                // Status icon
                Image(systemName: entry.success ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundColor(entry.success ? .green : .red)
                    .font(.body)

                VStack(alignment: .leading, spacing: 2) {
                    Text(formatDate(entry.date))
                        .font(.caption)
                        .fontWeight(.medium)

                    HStack(spacing: 12) {
                        if entry.itemsCount > 0 {
                            Label("\(entry.itemsCount) items", systemImage: "doc.text")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }

                        Text(formatDataSize(entry.dataSize))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()

                // Type indicator
                Text(entry.type == .full ? "Full" : "Notes")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(.systemGray5))
                    .cornerRadius(4)
            }
            .padding(.vertical, 4)
        }

        private func formatDate(_ date: Date) -> String {
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .abbreviated
            return formatter.localizedString(for: date, relativeTo: Date())
        }

        private func formatDataSize(_ bytes: Int64) -> String {
            ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        }
    }
#endif
