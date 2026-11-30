import SwiftUI

/// Settling a merge: what is going on, each file that needs a decision, and the way
/// to finish or give up.
struct GitConflictsView: View {
    let workspace: Workspace
    let git: GitModel
    let snapshot: GitSnapshot
    let path: String?

    private var remaining: [GitSnapshot.Change] { snapshot.conflicts }

    private var names: (ours: String, theirs: String) {
        let ours = snapshot.branch ?? String(localized: "current")
        if case .merge(let source) = snapshot.operation { return (ours, source) }
        return (ours, String(localized: "incoming"))
    }

    private var selected: GitSnapshot.Change? {
        remaining.first { $0.path == path } ?? remaining.first
    }

    var body: some View {
        if case .merge = snapshot.operation {
            VStack(spacing: 0) {
                header
                Divider()
                if let selected {
                    HStack(spacing: 0) {
                        files
                            .frame(width: 190)
                        Divider()
                        GitConflictFileView(
                            workspace: workspace,
                            git: git,
                            change: selected,
                            names: names
                        )
                        .id(selected.path)
                    }
                } else {
                    done
                }
            }
        } else {
            OutlineEmptyState(
                symbol: "checkmark",
                title: "No Merge Conflicts",
                message: "No merge is in progress."
            )
        }
    }

    private var header: some View {
        let total = max(git.conflictFiles.count, remaining.count)
        let settled = total - remaining.count
        return VStack(alignment: .leading, spacing: 6) {
            Text("Merging \(names.theirs) into \(names.ours)")
                .font(.system(size: 15, weight: .semibold))
            HStack(spacing: 10) {
                ProgressView(value: Double(settled), total: Double(max(total, 1)))
                    .frame(maxWidth: 160)
                Text("\(settled) of \(total) files resolved")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                if !remaining.isEmpty {
                    Button("Ask AI to Resolve", systemImage: "sparkles") {
                        workspace.gitAskAssistant(toResolve: remaining.map(\.path))
                    }
                    .disabled(workspace.agent.isRunning)
                }
                Button("Abort Merge") { workspace.gitAbortMerge() }
                    .disabled(!workspace.canChangeFilesWithGit)
            }
            .controlSize(.small)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var files: some View {
        let unsettled = Set(remaining.map(\.path))
        let all = git.conflictFiles.isEmpty ? remaining.map(\.path) : git.conflictFiles
        return ScrollView {
            VStack(spacing: 2) {
                ForEach(all, id: \.self) { file in
                    Button {
                        workspace.gitView = .conflicts(path: file)
                    } label: {
                        entry(file, isSettled: !unsettled.contains(file))
                    }
                    .buttonStyle(.plain)
                    .disabled(!unsettled.contains(file))
                }
            }
            .padding(6)
        }
    }

    private func entry(_ file: String, isSettled: Bool) -> some View {
        GitRow {
            Image(systemName: isSettled ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(isSettled ? .green : .orange)
            Text(file)
                .lineLimit(1)
                .truncationMode(.head)
                .foregroundStyle(isSettled ? .secondary : .primary)
        }
        .background(
            file == selected?.path ? Color.accentColor.opacity(0.18) : .clear,
            in: RoundedRectangle(cornerRadius: 5)
        )
        .help(file)
    }

    private var done: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 36))
                .foregroundStyle(.green)
            Text("All conflicts resolved.")
                .font(.system(size: 14, weight: .semibold))
            Button("Complete Merge") { workspace.gitFinishMerge() }
                .buttonStyle(.borderedProminent)
                .disabled(git.isBusy || workspace.agent.isRunning)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
