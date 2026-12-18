#if os(iOS) && !EXTENSION
    import TeumApple
    import SwiftUI

    // MARK: - Backup Repository Card

    struct BackupRepoCard: View {
        let repository: GitHubBackupDetector.BackupRepository
        let onSelect: () -> Void

        var body: some View {
            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 12) {
                    headerSection
                    statsSection
                    footerSection
                }
                .padding()
                .background(Color.secondary.opacity(0.05))
                .cornerRadius(12)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.accentColor.opacity(0.2), lineWidth: 1)
                )
            }
            .buttonStyle(PlainButtonStyle())
        }

        // MARK: - View Components

        private var headerSection: some View {
            HStack {
                Image(systemName: "folder.fill")
                    .foregroundColor(.accentColor)

                Text(repository.name)
                    .font(.system(.body, design: .monospaced))
                    .fontWeight(.medium)

                Spacer()

                if repository.isPrivate {
                    Image(systemName: "lock.fill")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }

        private var statsSection: some View {
            HStack(spacing: 16) {
                StatBadge(
                    icon: "doc.text",
                    value: "\(repository.notesCount)",
                    label: "Notes"
                )

                StatBadge(
                    icon: "internaldrive",
                    value: repository.displaySize,
                    label: "Size"
                )

                if let lastSync = repository.lastSync {
                    StatBadge(
                        icon: "clock",
                        value: RelativeDateTimeFormatter().localizedString(for: lastSync, relativeTo: Date()),
                        label: "Last Sync"
                    )
                }
            }
        }

        private var footerSection: some View {
            HStack {
                Label("Created \(repository.createdAt.formatted(date: .abbreviated, time: .omitted))",
                      systemImage: "calendar")
                    .font(.caption2)
                    .foregroundColor(.secondary)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    // MARK: - Stat Badge

    struct StatBadge: View {
        let icon: String
        let value: String
        let label: String

        var body: some View {
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.caption2)
                    Text(value)
                        .fontWeight(.medium)
                }
                .font(.caption)

                Text(label)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }

#endif // os(iOS) && !EXTENSION
