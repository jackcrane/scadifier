import SwiftUI

/// The Outline panel of a project: its folders and files, each file opening to
/// show its own structure. Files open in tabs are listed as they are being typed.
struct ProjectOutlineView: View {
    let workspace: Workspace
    let project: ProjectModel

    private var outline: OutlineModel { project.outline }
    private var tab: DocumentTab { workspace.activeTab }

    var body: some View {
        if let items = project.items {
            let tree = tree(from: items)
            VStack(spacing: 0) {
                header
                list(tree)
                OutlineFilterField(text: Bindable(outline).filter)
            }
            // The file in front is always open to view.
            .onChange(of: documentID, initial: true) {
                outline.expand(self.tree(from: items).trail(to: documentID).map(\.id))
            }
        } else {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var header: some View {
        HStack(spacing: 5) {
            Image(systemName: "folder.fill")
                .foregroundStyle(.secondary)
            Text(project.name)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .help(project.root.path)
        .contentShape(Rectangle())
        .contextMenu {
            ProjectItemMenu(workspace: workspace, url: project.root, isFolder: true, isRoot: true)
        }
    }

    @ViewBuilder private func list(_ tree: [OutlineItem]) -> some View {
        let rows = outline.rows(of: tree)
        if rows.isEmpty {
            if outline.filter.isEmpty {
                OutlineEmptyState(
                    symbol: "folder",
                    title: "No SCAD Files",
                    message: "Save a .scad file in this folder and it appears here."
                )
            } else {
                OutlineEmptyState(
                    symbol: "magnifyingglass",
                    title: "No Matches",
                    message: "Nothing in this project is named “\(outline.filter)”.",
                    actionTitle: "Clear Filter",
                    action: { outline.filter = "" }
                )
            }
        } else {
            let current = currentID(in: rows)
            let marks = marks
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(rows) { row in
                            entry(row, isCurrent: row.id == current, marks: marks)
                        }
                        if project.isTruncated {
                            Text("Only the first \(ProjectScan.maximumFiles) files are listed.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .padding(6)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 6)
                }
                .onChange(of: current) {
                    if let current { proxy.scrollTo(current) }
                }
            }
        }
    }

    @ViewBuilder private func entry(
        _ row: OutlineModel.Row,
        isCurrent: Bool,
        marks: GitStatusMarks
    ) -> some View {
        if row.item.kind == .section {
            OutlineSectionRow(name: row.item.name, depth: row.depth) { workspace.show(row.item) }
                .id(row.id)
        } else {
            OutlineRow(
                row: row,
                isCurrent: isCurrent,
                nameField: renameField(for: row.item),
                // Files and folders, not what is inside a file.
                status: row.item.kind == .folder || row.item.kind == .document ? marks[row.item.file] : nil
            ) {
                if row.item.kind == .folder {
                    outline.toggle(row.item)
                } else {
                    workspace.show(row.item)
                }
            } toggle: {
                if NSEvent.modifierFlags.contains(.option) {
                    outline.toggleAll(under: row.item)
                } else {
                    outline.toggle(row.item)
                }
            }
            .contextMenu { menu(for: row.item) }
            .id(row.id)
            if renameField(for: row.item) != nil, let renaming = workspace.renaming,
                let problem = renaming.problem(with: renaming.text)
            {
                Text(problem)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, CGFloat(row.depth) * 12 + 34)
                    .padding(.vertical, 2)
            }
        }
    }

    private var marks: GitStatusMarks {
        GitStatusMarks(root: FileIdentity.path(of: project.root), snapshot: project.git.snapshot)
    }

    /// The field for the entry being renamed here, if this is it.
    private func renameField(for item: OutlineItem) -> RenameField? {
        guard item.kind == .folder || item.kind == .document, let path = item.file,
            let renaming = workspace.renaming, renaming.place == .outline,
            FileIdentity.path(of: renaming.url) == path
        else { return nil }
        return RenameField(
            text: Binding(
                get: { workspace.renaming?.text ?? renaming.text },
                set: { workspace.renaming?.text = $0 }
            ),
            problem: renaming.problem(with:),
            finish: workspace.finishRename(taking:)
        )
    }

    /// For the folder's own files and folders, not for what is inside a file.
    @ViewBuilder private func menu(for item: OutlineItem) -> some View {
        if item.kind == .folder || item.kind == .document, let path = item.file,
            ProjectReferences.covers(FileIdentity.path(of: project.root), path)
        {
            ProjectItemMenu(
                workspace: workspace,
                url: URL(filePath: path, directoryHint: item.kind == .folder ? .isDirectory : .notDirectory),
                isFolder: item.kind == .folder
            )
        }
    }

    /// The identity of the entry for the file in front.
    private var documentID: String {
        tab.url.map { ProjectScan.documentID(FileIdentity.path(of: $0)) } ?? "tab:\(tab.id)"
    }

    /// The folder's tree, with open files as they stand, and the file in front
    /// ahead of it when it is not part of the folder.
    private func tree(from items: [OutlineItem]) -> [OutlineItem] {
        var tree = items
        for open in workspace.openTabs {
            guard let url = open.url, let live = open.editor.outline.items else { continue }
            let path = FileIdentity.path(of: url)
            let id = ProjectScan.documentID(path)
            let document = ProjectScan.document(name: open.name, file: path, id: id, symbols: live)
            tree = tree.replacing(documentID: id, with: document)
        }
        if workspace.hasOpenFile, tree.trail(to: documentID).isEmpty {
            let document = ProjectScan.document(
                name: tab.name,
                file: tab.url.map(FileIdentity.path(of:)),
                id: documentID,
                symbols: tab.editor.outline.items ?? []
            )
            tree.insert(document, at: 0)
        }
        return tree
    }

    /// The deepest entry on show that holds the caret, or else the file in front.
    private func currentID(in rows: [OutlineModel.Row]) -> String? {
        let symbols = (tab.editor.outline.items ?? []).path(to: tab.editor.outline.caret)
        let visible = Set(rows.map(\.id))
        let ids = [documentID] + symbols.map { documentID + $0.id }
        return ids.last { visible.contains($0) }
    }
}
