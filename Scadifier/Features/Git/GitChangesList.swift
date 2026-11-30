import SwiftUI

/// The upper half of the panel: the commit box over the merge, staged and unstaged
/// changes.
struct GitChangesList: View {
    let workspace: Workspace
    let git: GitModel
    let snapshot: GitSnapshot

    @AppStorage("gitMergeExpanded") private var showsMerge = true
    @AppStorage("gitStagedExpanded") private var showsStaged = true
    @AppStorage("gitUnstagedExpanded") private var showsUnstaged = true

    private var isMerging: Bool {
        if case .merge = snapshot.operation { true } else { false }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                GitCommitBox(workspace: workspace, git: git, snapshot: snapshot)
                if isMerging { merging }
                if case .other(let name) = snapshot.operation {
                    note("A \(name) is in progress. Finish it with the tool that started it.")
                }
                if !snapshot.conflicts.isEmpty { conflicts }
                if !snapshot.stagedChanges.isEmpty { staged }
                unstaged
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 6)
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
    }

    private var merging: some View {
        HStack(spacing: 6) {
            Button(snapshot.conflicts.isEmpty ? "View Merge" : "Resolve Conflicts") {
                workspace.gitView = .conflicts(path: nil)
            }
            Button("Abort Merge") { workspace.gitAbortMerge() }
                .disabled(!workspace.canChangeFilesWithGit)
        }
        .controlSize(.small)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    private var conflicts: some View {
        VStack(alignment: .leading, spacing: 0) {
            GitPanelHeader(title: "Merge Changes", isExpanded: $showsMerge, count: snapshot.conflicts.count) {
            }
            if showsMerge {
                ForEach(snapshot.conflicts) { change in
                    row(change, .conflicted, isStaged: false)
                }
            }
        }
    }

    private var staged: some View {
        let changes = snapshot.stagedChanges
        return VStack(alignment: .leading, spacing: 0) {
            GitPanelHeader(title: "Staged Changes", isExpanded: $showsStaged, count: changes.count) {
                GitIconButton("Unstage All Changes", "minus") { workspace.gitUnstage(changes) }
            }
            if showsStaged {
                ForEach(changes) { change in
                    row(change, change.staged ?? change.kind, isStaged: true)
                }
            }
        }
    }

    private var unstaged: some View {
        let changes = snapshot.unstagedChanges
        return VStack(alignment: .leading, spacing: 0) {
            GitPanelHeader(title: "Changes", isExpanded: $showsUnstaged, count: changes.count) {
                GitIconButton("Open All Changes", "doc.on.doc") { workspace.gitView = .changes(path: nil) }
                GitIconButton("Stage All Changes", "plus") { workspace.gitStage(changes) }
                    .disabled(changes.isEmpty)
            }
            if showsUnstaged {
                ForEach(changes) { change in
                    row(change, change.unstaged ?? change.kind, isStaged: false)
                }
            }
        }
    }

    private func row(
        _ change: GitSnapshot.Change,
        _ kind: GitSnapshot.Change.Kind,
        isStaged: Bool
    ) -> some View {
        GitChangeRow(
            workspace: workspace,
            git: git,
            change: change,
            kind: kind,
            isStaged: isStaged
        )
    }
}
