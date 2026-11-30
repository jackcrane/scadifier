import SwiftUI

/// The commit message over the Commit button, which becomes Sync when there is
/// nothing to commit but the branch and the remote differ.
struct GitCommitBox: View {
    let workspace: Workspace
    @Bindable var git: GitModel
    let snapshot: GitSnapshot

    private var showsSync: Bool {
        snapshot.changes.isEmpty && snapshot.operation == nil && snapshot.remote != nil
            && (snapshot.ahead > 0 || snapshot.behind > 0)
    }

    var body: some View {
        VStack(spacing: 6) {
            TextField(placeholder, text: $git.message, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
                .lineLimit(1...6)
            if showsSync {
                syncButton
            } else {
                commitButton
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    private var commitButton: some View {
        Button {
            workspace.gitCommit()
        } label: {
            Label("Commit", systemImage: "checkmark")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!workspace.canCommit)
    }

    /// No ⌘↩ here: a key meant to commit is not to push.
    private var syncButton: some View {
        Button {
            workspace.gitSync()
        } label: {
            Label(syncTitle, systemImage: "arrow.triangle.2.circlepath")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!workspace.canChangeFilesWithGit)
        .help("Pull, then push")
    }

    private var syncTitle: String {
        var title = String(localized: "Sync Changes")
        if snapshot.behind > 0 { title += " \(snapshot.behind)↓" }
        if snapshot.ahead > 0 { title += " \(snapshot.ahead)↑" }
        return title
    }

    private var placeholder: String {
        snapshot.branch.map { String(localized: "Message (⌘↩ to commit on “\($0)”)") }
            ?? String(localized: "Message (⌘↩ to commit)")
    }
}
