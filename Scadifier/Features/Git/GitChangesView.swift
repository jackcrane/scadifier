import SwiftUI

/// What has changed since the last commit, in one file or all of them.
struct GitChangesView: View {
    let workspace: Workspace
    let git: GitModel
    let snapshot: GitSnapshot
    let path: String?
    let open: (String) -> Void

    @State private var patch: GitPatch?
    @State private var failure: String?

    private struct Key: Equatable {
        var path: String?
        var generation: Int
    }

    private var changes: [GitSnapshot.Change] {
        snapshot.changes.filter { path == nil || $0.path == path }
    }

    private var request: GitComparisonModel.Request {
        GitComparisonModel.Request(
            before: snapshot.commits.first?.hash,
            changed: changes.map(\.path),
            path: path,
            originals: Dictionary(
                changes.compactMap { change in change.original.map { (change.path, $0) } }
            ) { first, _ in first }
        )
    }

    var body: some View {
        Group {
            if let failure {
                OutlineEmptyState(symbol: "exclamationmark.triangle", title: "Git Failed", message: failure)
            } else if changes.isEmpty {
                OutlineEmptyState(
                    symbol: "checkmark",
                    title: "No Changes",
                    message: "Nothing differs from the last commit."
                )
            } else if let patch {
                GitComparisonView(
                    workspace: workspace,
                    git: git,
                    request: request,
                    titles: ("HEAD", "Working Tree"),
                    patch: patch,
                    open: open
                )
            } else {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // Read again after anything that may have changed a file.
        .task(id: Key(path: path, generation: git.generation)) { await load() }
    }

    private func load() async {
        let changes = changes
        do {
            let read = try await git.repository.patch(of: changes)
            guard !Task.isCancelled else { return }
            patch = read
            failure = nil
        } catch is CancellationError {
        } catch {
            failure = error.localizedDescription
        }
    }
}
