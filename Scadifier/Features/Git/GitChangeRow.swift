import SwiftUI

/// A changed file: its name and folder, what can be done with it under the pointer,
/// and its status.
struct GitChangeRow: View {
    let workspace: Workspace
    let git: GitModel
    let change: GitSnapshot.Change
    /// How it stands in the group it is listed in.
    let kind: GitSnapshot.Change.Kind
    let isStaged: Bool

    @State private var isHovered = false

    private var name: String { (change.path as NSString).lastPathComponent }
    private var folder: String { (change.path as NSString).deletingLastPathComponent }
    private var url: URL { git.repository.root.appending(path: change.path) }
    private var isConflict: Bool { kind == .conflicted }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: show) {
                label
            }
            .buttonStyle(.plain)
            if isHovered { actions }
            Text(kind.letter)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(kind.color)
                .frame(width: 14)
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .frame(height: 22)
        .background(.primary.opacity(isHovered ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 4))
        .onHover { isHovered = $0 }
        .help(change.original.map { "\($0) → \(change.path)" } ?? change.path)
        .contextMenu { menu }
    }

    private var label: some View {
        HStack(spacing: 5) {
            Group {
                if name.lowercased().hasSuffix(".scad") {
                    SCADFileIcon(size: 13)
                        .foregroundStyle(Color.accentColor)
                } else {
                    Image(systemName: "doc")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 15)
            Text(name)
                .font(.system(size: 12))
                .strikethrough(kind == .deleted)
                .lineLimit(1)
                .layoutPriority(1)
            Text(folder)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.head)
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var actions: some View {
        GitIconButton("Open File", "doc.text", action: open)
        if isStaged {
            GitIconButton("Unstage Changes", "minus") { workspace.gitUnstage([change]) }
        } else if !isConflict {
            GitIconButton("Discard Changes", "arrow.uturn.backward") { workspace.gitDiscard(change) }
                .disabled(!workspace.canChangeFilesWithGit)
            GitIconButton("Stage Changes", "plus") { workspace.gitStage([change]) }
        }
    }

    @ViewBuilder private var menu: some View {
        Button("Open Changes", action: show)
        Button("Open File", action: open)
        Divider()
        if isConflict {
            Button("Accept Current") { workspace.gitResolve(change.path, .ours) }
            Button("Accept Incoming") { workspace.gitResolve(change.path, .theirs) }
            Button("Mark Resolved") { workspace.gitResolve(change.path, .resolved) }
        } else if isStaged {
            Button("Unstage Changes") { workspace.gitUnstage([change]) }
        } else {
            Button("Stage Changes") { workspace.gitStage([change]) }
            Button("Discard Changes…") { workspace.gitDiscard(change) }
                .disabled(!workspace.canChangeFilesWithGit)
        }
    }

    private func show() {
        workspace.gitView = isConflict ? .conflicts(path: change.path) : .changes(path: change.path)
    }

    private func open() {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        workspace.open(url)
        workspace.showEditor()
    }
}
