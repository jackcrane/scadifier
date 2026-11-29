import SwiftUI

/// The open files, side by side in the title bar.
struct DocumentTabBar: View {
    let workspace: Workspace

    var body: some View {
        HStack(spacing: 4) {
            ForEach(workspace.tabs) { tab in
                DocumentTabItem(
                    tab: tab,
                    isSelected: tab.id == workspace.activeTab.id,
                    select: { workspace.select(tab) },
                    close: { workspace.close(tab) }
                )
            }
            Button("New Tab", systemImage: "plus") { workspace.newDocument() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("New (⌘N)")
                .padding(.horizontal, 4)
            Spacer(minLength: 0)
        }
    }
}
