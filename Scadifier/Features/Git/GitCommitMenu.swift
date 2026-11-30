import AppKit
import SwiftUI

/// What can be done with a commit in the history.
struct GitCommitMenu: View {
    let workspace: Workspace
    let commit: GitSnapshot.Commit
    /// Whether the branch may be changed just now.
    let canChange: Bool

    var body: some View {
        Button("Copy Commit ID") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(commit.hash, forType: .string)
        }
        Button("New Branch from Here…") { workspace.gitNewBranch(from: commit.hash) }
            .disabled(!canChange)
        Button("Revert…") { workspace.gitRevert(commit) }
            .disabled(!canChange)
    }
}
