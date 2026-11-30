import SwiftUI

/// The File menu, and moving between tabs.
struct FileCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    /// The window the commands act on, even while Settings or another is in front.
    private var workspace: Workspace? { Workspace.frontmost }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New") { inWindow { $0.newDocument() } }
                .keyboardShortcut("n")
            Button("New Project…") {
                if let folder = Workspace.chooseNewProject() { inWindow { $0.openNewProject(folder) } }
            }
            Button("New Window") { openWindow(id: Workspace.windowID) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Divider()
            Button("Open…") {
                let urls = Workspace.chooseFiles()
                guard !urls.isEmpty else { return }
                inWindow { workspace in
                    for url in urls { workspace.open(url) }
                }
            }
            .keyboardShortcut("o")
            Button("Open Folder…") {
                if let url = Workspace.chooseFolder() { inWindow { $0.open(url) } }
            }
            .keyboardShortcut("o", modifiers: [.command, .shift])
            Button("Close Folder") { workspace?.closeProject() }
            Button("Convert to Project…") { workspace?.convertToProject() }
            OpenRecentMenu { entry in inWindow { $0.open(recent: entry) } }
        }
        CommandGroup(replacing: .saveItem) {
            // ⌘W closes a tab here, and the window anywhere else.
            Button("Close") {
                if let workspace = Workspace.key, workspace.gitView != nil {
                    workspace.closeGitTab()
                } else if let workspace = Workspace.key, workspace.hasOpenFile {
                    workspace.close(workspace.activeTab)
                } else {
                    NSApp.keyWindow?.performClose(nil)
                }
            }
            .keyboardShortcut("w")
            Button("Close Window") { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut("w", modifiers: [.command, .shift])
            Divider()
            Button("Save") {
                if let workspace { workspace.save(workspace.activeTab) }
            }
            .keyboardShortcut("s")
            Button("Save As…") {
                if let workspace { workspace.saveAs(workspace.activeTab) }
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .printItem) {
            Button("Print…") {
                if let workspace = Workspace.key { PrintJob.run(for: workspace) }
            }
            .keyboardShortcut("p")
        }
        CommandGroup(before: .windowList) {
            Button("Show Next File") { workspace?.selectNeighbor(1) }
                .keyboardShortcut(.tab, modifiers: .control)
            Button("Show Previous File") { workspace?.selectNeighbor(-1) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
            Button("Move Tab Left") { workspace?.moveActiveTab(by: -1) }
            Button("Move Tab Right") { workspace?.moveActiveTab(by: 1) }
            Divider()
        }
    }

    private func inWindow(_ action: @escaping (Workspace) -> Void) {
        Workspace.inWindow(openWindow, action)
    }
}

/// A view of its own, so that the menu follows the list.
private struct OpenRecentMenu: View {
    let open: (RecentFiles.Entry) -> Void
    private let recents = RecentFiles.shared

    var body: some View {
        Menu("Open Recent") {
            ForEach(recents.entries) { entry in
                Button(entry.url.lastPathComponent) { open(entry) }
            }
            Divider()
            Button("Clear Menu") { recents.clear() }
                .disabled(recents.entries.isEmpty)
        }
    }
}
