import SwiftUI

/// The sidebar's Git panel. Only projects have repositories.
struct GitSidebarView: View {
    var workspace: Workspace?

    var body: some View {
        if let workspace, let git = workspace.git {
            panel(workspace, git)
                // Another project, another reading of it.
                .task(id: git.repository.root) {
                    await git.refresh()
                    // For as long as the panel is on show.
                    while !Task.isCancelled {
                        await git.fetchQuietly()
                        try? await Task.sleep(for: .seconds(180))
                    }
                }
        } else {
            OutlineEmptyState(
                symbol: "arrow.triangle.branch",
                title: "No Project Open",
                message: "Open a folder to use git.",
                actionTitle: String(localized: "Open Folder…")
            ) {
                if let url = Workspace.chooseFolder() { workspace?.open(url) }
            }
        }
    }

    @ViewBuilder private func panel(_ workspace: Workspace, _ git: GitModel) -> some View {
        switch git.state {
        case .loading:
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .unavailable:
            OutlineEmptyState(
                symbol: "exclamationmark.triangle",
                title: "Git Is Missing",
                message: "No git was found, and none is included in this build."
            )
        case .noRepository:
            OutlineEmptyState(
                symbol: "arrow.triangle.branch",
                title: "No Repository",
                message: "This project has no git repository.",
                actionTitle: String(localized: "Initialize Repository")
            ) {
                workspace.gitInitialize()
            }
        case .failed(let reason):
            OutlineEmptyState(
                symbol: "exclamationmark.triangle",
                title: "Git Failed",
                message: reason,
                actionTitle: String(localized: "Try Again")
            ) {
                Task { await git.refresh() }
            }
        case .ready(let snapshot):
            GitRepositoryView(workspace: workspace, git: git, snapshot: snapshot)
        }
    }
}

#Preview {
    GitSidebarView()
}
