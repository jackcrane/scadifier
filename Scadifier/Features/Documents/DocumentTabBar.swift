import SwiftUI

/// The app's name, then the open files as tabs, each as
/// wide as its name. Tabs there is no room for are scrolled to. The selected tab
/// opens onto the panes below it.
struct DocumentTabBar: View {
    static let tabHeight: CGFloat = 26

    let workspace: Workspace

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            Text(verbatim: "Scadifier")
                .font(.headline)
                .fixedSize()
                .padding(.horizontal, 12)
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
            PaneLayoutPicker(workspace: workspace)
                .frame(height: Self.tabHeight)
        }
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        // In the room above the tabs, where a row of them cannot clip it.
        .overlay(alignment: .top) { renameProblem }
        // The rule between title bar and panes, which the selected tab covers.
        .background(alignment: .bottom) { Hairline() }
    }

    /// Why the name being typed on a tab cannot be had.
    @ViewBuilder private var renameProblem: some View {
        if let renaming = workspace.renaming, case .tab = renaming.place,
            let problem = renaming.problem(with: renaming.text)
        {
            Text(problem)
                .font(.system(size: 11))
                .foregroundStyle(.red)
                .lineLimit(1)
                .padding(.top, 6)
                .allowsHitTesting(false)
        }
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
            ForEach(workspace.openTabs) { tab in
                DocumentTabItem(
                    workspace: workspace,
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
