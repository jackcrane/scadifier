import SwiftUI

/// The app's name, then the open files as tabs, each only as wide as its name.
/// The selected tab opens onto the panes below it.
struct DocumentTabBar: View {
    static let tabHeight: CGFloat = 26

    let workspace: Workspace

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            Text(verbatim: "Scadifier")
                .font(.headline)
                .padding(.horizontal, 12)
                .frame(height: Self.tabHeight)
            // By their bottoms: centering would lift the selected tab off the rule.
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(workspace.tabs) { tab in
                    DocumentTabItem(
                        tab: tab,
                        isSelected: tab.id == workspace.activeTab.id,
                        select: { workspace.select(tab) },
                        rename: { workspace.saveOrRename(tab) },
                        close: { workspace.close(tab) }
                    )
                }
            }
            Button("New Tab", systemImage: "plus") { workspace.newDocument() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("New (⌘N)")
                .frame(width: 28, height: Self.tabHeight)
            Spacer(minLength: 0)
        }
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        // The rule between title bar and panes, which the selected tab covers.
        .background(alignment: .bottom) { Hairline() }
    }
}
