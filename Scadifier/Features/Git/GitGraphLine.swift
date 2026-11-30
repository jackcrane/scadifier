import SwiftUI

/// One commit in the panel's graph: its subject, with who made it or what points at
/// it.
struct GitGraphLine: View {
    let workspace: Workspace
    let row: GitGraph.Row
    let width: Int
    let height: CGFloat
    let canChange: Bool

    @State private var isHovered = false

    private var commit: GitSnapshot.Commit { row.commit }
    private var isHead: Bool { commit.refs.contains { $0 == "HEAD" || $0.hasPrefix("HEAD -> ") } }

    var body: some View {
        Button {
            workspace.gitView = .history(commit: commit.hash)
        } label: {
            HStack(spacing: 5) {
                GitGraphView(row: row, width: width, height: height)
                Text(commit.subject)
                    .font(.system(size: 12, weight: isHead ? .semibold : .regular))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if commit.refs.isEmpty {
                    Text(commit.author)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: 60, alignment: .trailing)
                } else {
                    GitRefBadges(refs: commit.refs)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(.primary.opacity(isHovered ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 4))
        .onHover { isHovered = $0 }
        .help("\(commit.subject)\n\(commit.short) · \(commit.author)")
        .contextMenu {
            GitCommitMenu(workspace: workspace, commit: commit, canChange: canChange)
        }
    }
}
