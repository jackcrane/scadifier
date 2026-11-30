import SwiftUI

/// Every branch's history as a graph, over what the commit picked in it changed.
struct GitHistoryView: View {
    let workspace: Workspace
    let git: GitModel
    let snapshot: GitSnapshot
    let selected: String?
    let open: (String) -> Void

    @State private var patch: GitPatch?
    @State private var message = ""

    private var commit: GitSnapshot.Commit? {
        let rows = snapshot.graph.rows
        return (rows.first { $0.commit.hash == selected } ?? rows.first)?.commit
    }

    var body: some View {
        if snapshot.graph.rows.isEmpty {
            OutlineEmptyState(
                symbol: "clock",
                title: "No History",
                message: "Commits appear here once there are some."
            )
        } else {
            VSplitView {
                list
                    .frame(minHeight: 100, idealHeight: 260)
                details
                    .frame(minHeight: 100, maxHeight: .infinity)
            }
        }
    }

    private var list: some View {
        let canChange = workspace.canChangeFilesWithGit && snapshot.operation == nil
        return ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(snapshot.graph.rows) { row in
                        Button {
                            workspace.gitView = .history(commit: row.commit.hash)
                        } label: {
                            entry(row)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            GitCommitMenu(workspace: workspace, commit: row.commit, canChange: canChange)
                        }
                    }
                }
            }
            .onChange(of: selected, initial: true) {
                if let selected { scroll.scrollTo(selected) }
            }
        }
    }

    private func entry(_ row: GitGraph.Row) -> some View {
        let commit = row.commit
        return HStack(spacing: 8) {
            GitGraphView(row: row, width: snapshot.graph.width)
            GitRefBadges(refs: commit.refs)
            Text(commit.subject)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(commit.author)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: 120, alignment: .leading)
            Text(commit.date, format: .dateTime.month().day().hour().minute())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(commit.short)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 10)
        .frame(height: GitGraphView.rowHeight)
        .background(commit.hash == self.commit?.hash ? Color.accentColor.opacity(0.18) : .clear)
        .contentShape(Rectangle())
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let commit {
                VStack(alignment: .leading, spacing: 3) {
                    ScrollView {
                        Text(message.isEmpty ? commit.subject : message)
                            .font(.system(size: 12))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 60)
                    .fixedSize(horizontal: false, vertical: true)
                    Text(
                        "\(commit.short) · \(commit.author) · \(commit.date, format: .dateTime.year().month().day().hour().minute())"
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
                .textSelection(.enabled)
                .padding(10)
                Divider()
            }
            if let commit, let patch {
                GitComparisonView(
                    workspace: workspace,
                    git: git,
                    request: request(commit, patch),
                    titles: ("Before", "After"),
                    patch: patch,
                    open: open
                )
                // Each commit is looked at afresh.
                .id(commit.hash)
            } else {
                Color.clear
            }
        }
        .task(id: commit?.hash) { await load() }
        .onChange(of: commit?.hash) { patch = nil }
    }

    private func request(_ commit: GitSnapshot.Commit, _ patch: GitPatch) -> GitComparisonModel.Request {
        GitComparisonModel.Request(
            before: commit.parents.first,
            after: commit.hash,
            changed: patch.files.map(\.path),
            originals: Dictionary(
                patch.files.compactMap { file in file.original.map { (file.path, $0) } }
            ) { first, _ in first }
        )
    }

    private func load() async {
        patch = nil
        message = ""
        guard let hash = commit?.hash else { return }
        let text = try? await git.repository.message(of: hash)
        let read = try? await git.repository.patch(ofCommit: hash)
        guard !Task.isCancelled else { return }
        message = text ?? ""
        patch = read ?? GitPatch()
    }
}
