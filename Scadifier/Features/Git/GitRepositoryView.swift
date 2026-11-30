import SwiftUI

/// The Git panel for a project that has a repository, laid out as VS Code's Source
/// Control is: changes above, the graph below.
struct GitRepositoryView: View {
    let workspace: Workspace
    let git: GitModel
    let snapshot: GitSnapshot

    @AppStorage("gitChangesExpanded") private var showsChanges = true
    @AppStorage("gitGraphExpanded") private var showsGraph = true

    var body: some View {
        VStack(spacing: 0) {
            GitPanelTitle(workspace: workspace, git: git, snapshot: snapshot)
            if showsChanges, showsGraph {
                VSplitView {
                    changes
                        .frame(minHeight: 90, maxHeight: .infinity)
                    graph
                        .frame(minHeight: 60, maxHeight: .infinity)
                }
            } else {
                changes
                    .frame(maxHeight: showsChanges ? .infinity : nil)
                graph
                    .frame(maxHeight: showsGraph ? .infinity : nil)
                if !showsChanges, !showsGraph { Spacer(minLength: 0) }
            }
        }
    }

    private var changes: some View {
        VStack(spacing: 0) {
            GitPanelHeader(title: "Changes", isExpanded: $showsChanges) {}
                .padding(.horizontal, 4)
            if showsChanges {
                GitChangesList(workspace: workspace, git: git, snapshot: snapshot)
            }
        }
    }

    private var graph: some View {
        VStack(spacing: 0) {
            Divider()
            GitPanelHeader(title: "Graph", isExpanded: $showsGraph) {
                GitIconButton("Open History", "clock") { workspace.gitView = .history(commit: nil) }
                if snapshot.remote != nil {
                    GitIconButton("Fetch", "arrow.down.circle.dotted") { workspace.gitFetch() }
                    GitIconButton("Pull", "arrow.down.to.line") { workspace.gitPull() }
                        .disabled(!workspace.canChangeFilesWithGit || snapshot.operation != nil)
                    GitIconButton("Push", "arrow.up.to.line") { workspace.gitPush() }
                        .disabled(snapshot.commits.isEmpty)
                }
                GitIconButton("Refresh", "arrow.clockwise") { Task { await git.refresh() } }
            }
            .padding(.horizontal, 4)
            if showsGraph {
                GitGraphList(workspace: workspace, snapshot: snapshot)
            }
        }
    }
}
