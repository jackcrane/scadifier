import SwiftUI

/// What a right click on a file or folder of the project offers.
struct ProjectItemMenu: View {
    let workspace: Workspace
    let url: URL
    let isFolder: Bool
    /// The project folder itself, which is not to be renamed or removed from here.
    var isRoot = false

    var body: some View {
        if isFolder {
            Button("New File…") { workspace.newFile(in: url) }
            Button("New Folder…") { workspace.newFolder(in: url) }
        } else {
            Button("Open") { workspace.open(url) }
        }
        if !isRoot {
            Divider()
            Button("Rename") { workspace.renaming = Renaming(url: url, place: .outline) }
            Button("Duplicate") { workspace.duplicate(url) }
            Button("Move to Trash", role: .destructive) { workspace.trash(url) }
        }
        Divider()
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.path, forType: .string)
        }
    }
}
