import SwiftUI

/// What fills the panes' place once the last tab is closed.
struct EmptyWorkspaceView: View {
    let workspace: Workspace

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "cube")
                .font(.system(size: 44, weight: .ultraLight))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text("No File Open")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
            if workspace.project != nil {
                Text("Choose a file in the Outline.")
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button("New File") { workspace.newDocument() }
                    .help("New (⌘N)")
                Button("Open…") {
                    for url in Workspace.chooseFiles() { workspace.open(url) }
                }
                .help("Open (⌘O)")
                Button("Open Folder…") {
                    if let url = Workspace.chooseFolder() { workspace.open(url) }
                }
                .help("Open Folder (⇧⌘O)")
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(EditorTheme.scadifier.background.color)
    }
}
