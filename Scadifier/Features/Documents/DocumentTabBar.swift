import SwiftUI

/// The sidebar's button and the app's name, then the open files as tabs, each as
/// wide as its name. Tabs there is no room for are scrolled to. The selected tab
/// opens onto the panes below it.
struct DocumentTabBar: View {
    static let tabHeight: CGFloat = 26

    let workspace: Workspace

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            Button("Toggle Sidebar", systemImage: "sidebar.left") { workspace.toggleSidebar() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Show or hide the sidebar")
                .frame(width: 28, height: Self.tabHeight)
                .padding(.leading, 4)
            Text(verbatim: "Scadifier")
                .font(.headline)
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(height: Self.tabHeight)
            // As they are while they fit, so that the plus follows the last one.
            ViewThatFits(in: .horizontal) {
                tabs
                scrollingTabs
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

    private var scrollingTabs: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) { tabs }
                .scrollIndicators(.never)
                // The selected tab is brought into sight, as when one is added.
                .onChange(of: workspace.activeTab.id, initial: true) {
                    // Once it has been laid out.
                    Task { scroll.scrollTo(workspace.activeTab.id) }
                }
        }
        .frame(height: Self.tabHeight)
    }

    // By their bottoms: centering would lift the selected tab off the rule.
    private var tabs: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(workspace.tabs) { tab in
                DocumentTabItem(
                    tab: tab,
                    isSelected: tab.id == workspace.activeTab.id,
                    select: { workspace.select(tab) },
                    rename: { workspace.saveOrRename(tab) },
                    close: { workspace.close(tab) }
                )
                .id(tab.id)
            }
        }
    }
}
