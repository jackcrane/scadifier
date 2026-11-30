import SwiftUI

/// What the git tab holds, in place of the editor and viewer.
struct GitDetailView: View {
    let workspace: Workspace
    let git: GitModel
    let selection: GitViewSelection

    var body: some View {
        VStack(spacing: 0) {
            bar
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task { await git.refresh() }
    }

    private enum Mode {
        case changes, history, conflicts
    }

    private var isMerging: Bool {
        if case .merge = git.snapshot?.operation { true } else { false }
    }

    private var bar: some View {
        HStack(spacing: 10) {
            Picker("View", selection: mode) {
                Text("Changes").tag(Mode.changes)
                Text("History").tag(Mode.history)
                if isMerging || mode.wrappedValue == .conflicts {
                    Text("Conflicts").tag(Mode.conflicts)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            if case .changes(let path?) = selection {
                Text(path)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.head)
                Button("Show All Changes") { workspace.gitView = .changes(path: nil) }
                    .controlSize(.small)
            }
            Spacer(minLength: 0)
            if mode.wrappedValue != .conflicts {
                Picker("Compare", selection: Bindable(workspace).gitComparesVisually) {
                    Text("Visual").tag(true)
                    Text("Code").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private var mode: Binding<Mode> {
        Binding {
            switch selection {
            case .changes: .changes
            case .history: .history
            case .conflicts: .conflicts
            }
        } set: { mode in
            workspace.gitView =
                switch mode {
                case .changes: .changes(path: nil)
                case .history: .history(commit: nil)
                case .conflicts: .conflicts(path: nil)
                }
        }
    }

    @ViewBuilder private var content: some View {
        if let snapshot = git.snapshot {
            switch selection {
            case .changes(let path):
                GitChangesView(
                    git: git,
                    snapshot: snapshot,
                    path: path,
                    isVisual: workspace.gitComparesVisually,
                    open: open
                )
                // Not showing one file's changes while another's are read.
                .id(path)
            case .conflicts(let path):
                GitConflictsView(workspace: workspace, git: git, snapshot: snapshot, path: path)
            case .history(let commit):
                GitHistoryView(
                    workspace: workspace,
                    git: git,
                    snapshot: snapshot,
                    selected: commit,
                    isVisual: workspace.gitComparesVisually,
                    open: open
                )
            }
        } else {
            ProgressView()
                .controlSize(.small)
        }
    }

    private func open(_ path: String) {
        let url = git.repository.root.appending(path: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            NSSound.beep()
            return
        }
        workspace.open(url)
        workspace.showEditor()
    }
}
