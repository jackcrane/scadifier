import SwiftUI

/// The Git panel for a project that has a repository.
struct GitRepositoryView: View {
    let workspace: Workspace
    let git: GitModel
    let snapshot: GitSnapshot

    private var canChangeFiles: Bool { workspace.canChangeFilesWithGit }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if let operation = snapshot.operation { banner(operation) }
                if !snapshot.conflicts.isEmpty { conflicts }
                changes
                history
                remotes
            }
            .padding(8)
        }
    }

    // MARK: Branch

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                branchMenu
                if git.isBusy {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            if !snapshot.remotes.isEmpty {
                HStack(spacing: 4) {
                    Button("Fetch") { workspace.gitFetch() }
                    Button {
                        workspace.gitPull()
                    } label: {
                        Text(snapshot.behind > 0 ? "Pull ↓\(snapshot.behind)" : "Pull")
                    }
                    .disabled(!canChangeFiles || snapshot.operation != nil)
                    Button {
                        workspace.gitPush()
                    } label: {
                        Text(snapshot.ahead > 0 ? "Push ↑\(snapshot.ahead)" : "Push")
                    }
                    .disabled(snapshot.commits.isEmpty)
                }
                .controlSize(.small)
                .disabled(git.isBusy)
            }
        }
    }

    private var branchMenu: some View {
        let current = snapshot.branch
        let others = snapshot.localBranches.filter { $0.name != current }
        return Menu {
            Section("Switch To") {
                ForEach(others) { branch in
                    Button(branch.name) { workspace.gitSwitch(to: branch) }
                }
                if !snapshot.remoteBranches.isEmpty {
                    Menu("Remote Branches") {
                        ForEach(snapshot.remoteBranches) { branch in
                            Button(branch.name) { workspace.gitSwitch(to: branch) }
                        }
                    }
                }
            }
            .disabled(!canChangeFiles || snapshot.operation != nil)
            Divider()
            Button("New Branch…") { workspace.gitNewBranch() }
                .disabled(!canChangeFiles || snapshot.operation != nil)
            if let current {
                Menu("Merge into “\(current)”") {
                    ForEach(others + snapshot.remoteBranches) { branch in
                        Button(branch.name) { workspace.gitMerge(branch.name) }
                    }
                }
                .disabled(
                    !canChangeFiles || snapshot.operation != nil || snapshot.commits.isEmpty
                        || (others.isEmpty && snapshot.remoteBranches.isEmpty)
                )
                Button("Rename “\(current)”…") { workspace.gitRenameBranch(current) }
                    .disabled(snapshot.commits.isEmpty)
            }
            Menu("Delete Branch") {
                ForEach(others) { branch in
                    Button(branch.name) { workspace.gitDeleteBranch(branch.name) }
                }
            }
            .disabled(others.isEmpty)
        } label: {
            Label(current ?? String(localized: "No branch"), systemImage: "arrow.triangle.branch")
        }
        .help("Branches")
    }

    private func banner(_ operation: GitSnapshot.Operation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch operation {
            case .merge(let source):
                Text("Merging \(source)")
                    .font(.system(size: 12, weight: .semibold))
                Text(
                    snapshot.conflicts.isEmpty
                        ? "Commit to finish the merge."
                        : "Settle the conflicts, then commit."
                )
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                Button("Abort Merge") { workspace.gitAbortMerge() }
                    .controlSize(.small)
                    .disabled(!canChangeFiles)
            case .other(let name):
                Text("A \(name) is in progress. Finish it with the tool that started it.")
                    .font(.system(size: 11))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(EditorTheme.scadifier.warning.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
    }

    // MARK: Files

    private func open(_ path: String) {
        let url = git.repository.root.appending(path: path)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        workspace.open(url)
        workspace.showEditor()
    }

    private var conflicts: some View {
        GitSection(title: "Conflicts", count: snapshot.conflicts.count) {
            ForEach(snapshot.conflicts) { change in
                GitRow {
                    Button {
                        open(change.path)
                    } label: {
                        Label(change.path, systemImage: "exclamationmark.triangle.fill")
                            .lineLimit(1)
                            .truncationMode(.head)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    Menu("Resolve") {
                        resolutions(change)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(!canChangeFiles)
                }
                .help(change.path)
                .contextMenu { resolutions(change).disabled(!canChangeFiles) }
            }
        }
    }

    @ViewBuilder private func resolutions(_ change: GitSnapshot.Change) -> some View {
        Button(change.isMissingInOurs ? "Use Ours (Delete File)" : "Use Ours (Current Branch)") {
            workspace.gitResolve(change.path, .ours)
        }
        Button(change.isMissingInTheirs ? "Use Theirs (Delete File)" : "Use Theirs (Merged Branch)") {
            workspace.gitResolve(change.path, .theirs)
        }
        Button("Mark as Resolved") { workspace.gitResolve(change.path, .resolved) }
    }

    private var changed: [GitSnapshot.Change] {
        snapshot.changes.filter { $0.kind != .conflicted }
    }

    private var changes: some View {
        let changed = changed
        let isMerging = snapshot.operation != nil
        return GitSection(title: "Changes", count: changed.count) {
            if changed.isEmpty {
                Text("No changes since the last commit.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
            }
            ForEach(changed) { change in
                row(change, isMerging: isMerging)
            }
            if !changed.isEmpty || isMerging {
                GitCommitBox(workspace: workspace, git: git, isDisabled: isCommitDisabled)
            }
        }
    }

    private var isCommitDisabled: Bool {
        if git.isBusy || !snapshot.conflicts.isEmpty { return true }
        // A merge is committed whole; otherwise something has to be chosen.
        if snapshot.operation != nil { return false }
        for change in changed where git[includes: change.path] {
            return false
        }
        return true
    }

    private func row(_ change: GitSnapshot.Change, isMerging: Bool) -> some View {
        GitRow {
            // A merge is committed whole.
            if !isMerging {
                @Bindable var git = git
                Toggle("Include in commit", isOn: $git[includes: change.path])
                    .labelsHidden()
            }
            Button {
                open(change.path)
            } label: {
                HStack(spacing: 4) {
                    Text(change.path)
                        .lineLimit(1)
                        .truncationMode(.head)
                    Spacer(minLength: 0)
                    Text(letter(change.kind))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .help("\(change.path) (\(change.kind.rawValue))")
        .contextMenu {
            Button("Open") { open(change.path) }
            Button("Discard Changes…") { workspace.gitDiscard(change) }
                .disabled(
                    !canChangeFiles || isMerging || snapshot.commits.isEmpty && change.kind != .untracked
                )
        }
    }

    private func letter(_ kind: GitSnapshot.Change.Kind) -> String {
        switch kind {
        case .modified: "M"
        case .added: "A"
        case .deleted: "D"
        case .renamed: "R"
        case .untracked: "U"
        case .conflicted: "!"
        }
    }

    // MARK: History

    @ViewBuilder private var history: some View {
        if !snapshot.commits.isEmpty {
            GitSection(title: "History") {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(snapshot.commits) { commit in
                        GitRow {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(commit.subject)
                                    .lineLimit(1)
                                Text(
                                    "\(commit.short) · \(commit.author) · \(commit.date, format: .relative(presentation: .named))"
                                )
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            }
                        }
                        .help(commit.subject)
                        .contextMenu {
                            Button("Copy Commit ID") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(commit.hash, forType: .string)
                            }
                            Button("New Branch from Here…") { workspace.gitNewBranch(from: commit.hash) }
                                .disabled(!canChangeFiles || snapshot.operation != nil)
                            Button("Revert…") { workspace.gitRevert(commit) }
                                .disabled(!canChangeFiles || snapshot.operation != nil)
                        }
                    }
                }
            }
        }
    }

    // MARK: Remotes

    private var remotes: some View {
        GitSection(title: "Remotes", add: ("Add Remote…", { workspace.gitAddRemote() })) {
            if snapshot.remotes.isEmpty {
                Text("Optional. Add one, such as a GitHub repository, to share or back up your work.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
            }
            ForEach(snapshot.remotes) { remote in
                GitRow {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(remote.name)
                        Text(remote.url)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .help(remote.url)
                .contextMenu {
                    if let server = GitSettings.server(of: remote.url) {
                        Button("Log In…") { _ = workspace.askCredential(for: server) }
                    }
                    Button("Change Address…") { workspace.gitEditRemote(remote) }
                    Button("Remove…") { workspace.gitRemoveRemote(remote) }
                }
            }
        }
    }
}
