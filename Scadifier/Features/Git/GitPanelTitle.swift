import SwiftUI

/// The panel's title, the branch, and the menu of everything else.
struct GitPanelTitle: View {
    let workspace: Workspace
    let git: GitModel
    let snapshot: GitSnapshot

    private var current: String? { snapshot.branch }
    private var others: [GitSnapshot.Branch] { snapshot.localBranches.filter { $0.name != current } }
    private var canChange: Bool { workspace.canChangeFilesWithGit && snapshot.operation == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text("Source Control")
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                if git.isBusy {
                    ProgressView()
                        .controlSize(.small)
                }
                moreMenu
            }
            HStack(spacing: 6) {
                branchMenu
                Spacer(minLength: 0)
                if snapshot.upstream != nil, snapshot.ahead + snapshot.behind > 0 {
                    Button("↓\(snapshot.behind) ↑\(snapshot.ahead)") { workspace.gitSync() }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11))
                        .help("Sync: pull, then push")
                        .disabled(!canChange)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    private var branchMenu: some View {
        Menu {
            Button("Create Branch…") { workspace.gitNewBranch() }
            if !others.isEmpty {
                Section("Branches") {
                    ForEach(others) { branch in
                        Button(branch.name) { workspace.gitSwitch(to: branch) }
                    }
                }
            }
            if !snapshot.remoteBranches.isEmpty {
                Section("Remote Branches") {
                    ForEach(snapshot.remoteBranches) { branch in
                        Button(branch.name) { workspace.gitSwitch(to: branch) }
                    }
                }
            }
        } label: {
            Label(current ?? String(localized: "detached HEAD"), systemImage: "arrow.triangle.branch")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(!canChange)
        .help("Switch Branch")
    }

    private var moreMenu: some View {
        Menu {
            Button("Pull") { workspace.gitPull() }
                .disabled(snapshot.remote == nil || !canChange)
            Button("Push") { workspace.gitPush() }
                .disabled(snapshot.remote == nil || snapshot.commits.isEmpty)
            Button("Sync") { workspace.gitSync() }
                .disabled(snapshot.remote == nil || !canChange || snapshot.commits.isEmpty)
            Button("Fetch") { workspace.gitFetch() }
                .disabled(snapshot.remote == nil)
            Divider()
            branchActions
            Divider()
            remoteActions
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More Actions")
        .accessibilityLabel("More Actions")
    }

    @ViewBuilder private var branchActions: some View {
        let deletable = others.filter { $0.name != GitRepository.defaultBranch }
        Menu("Merge Branch") {
            ForEach(others + snapshot.remoteBranches) { branch in
                Button(branch.name) { workspace.gitMerge(branch.name) }
            }
        }
        .disabled(!canChange || snapshot.commits.isEmpty)
        if let current, current != GitRepository.defaultBranch {
            Button("Rename Branch…") { workspace.gitRenameBranch(current) }
                .disabled(snapshot.commits.isEmpty)
        }
        Menu("Delete Branch") {
            ForEach(deletable) { branch in
                Button(branch.name) { workspace.gitDeleteBranch(branch.name) }
            }
        }
        .disabled(deletable.isEmpty)
    }

    @ViewBuilder private var remoteActions: some View {
        if let remote = snapshot.remote {
            Section(remote.url) {
                if let server = GitSettings.server(of: remote.url) {
                    Button("Log In to Remote…") { _ = workspace.askCredential(for: server) }
                }
                Button("Change Remote URL…") { workspace.gitEditRemote(remote) }
                Button("Remove Remote…") { workspace.gitRemoveRemote(remote) }
            }
        } else {
            Button("Add Remote…") { workspace.gitAddRemote() }
        }
    }
}
