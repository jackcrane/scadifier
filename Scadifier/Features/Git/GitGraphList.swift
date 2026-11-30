import SwiftUI

/// The lower half of the panel: history, a commit to a line.
struct GitGraphList: View {
    let workspace: Workspace
    let snapshot: GitSnapshot

    /// The panel has room for the newest; the rest are in the history view.
    private static let shown = 100
    private static let rowHeight: CGFloat = 22

    var body: some View {
        let graph = snapshot.graph
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(graph.rows.prefix(Self.shown)) { row in
                    GitGraphLine(
                        workspace: workspace,
                        row: row,
                        width: graph.width,
                        height: Self.rowHeight,
                        canChange: workspace.canChangeFilesWithGit && snapshot.operation == nil
                    )
                }
            }
            .padding(.horizontal, 4)
        }
    }
}
