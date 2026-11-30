import SwiftUI

/// The app's name, then the open files as tabs, each as
/// wide as its name. Tabs there is no room for are scrolled to. The selected tab
/// opens onto the panes below it.
struct DocumentTabBar: View {
    static let tabHeight: CGFloat = 26

    nonisolated private static let row = "tabs"
    private static let spacing: CGFloat = 2

    let workspace: Workspace

    /// The tab being dragged along the row, and where it is held.
    private struct Drag {
        var id: UUID
        /// From the tab's leading edge to the pointer.
        var grip: CGFloat
        var pointer: CGFloat
    }

    @State private var drag: Drag?
    /// Places are worked out from widths: a tab's measured place would include how
    /// far it has been dragged, which is itself worked out from its place.
    @State private var widths: [UUID: CGFloat] = [:]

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
            // Over what shows, not the row, which may be scrolled out past it.
            .overlay(WindowHold())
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
                // So is one dragged past what shows.
                .onChange(of: workspace.openTabs.map(\.id)) {
                    if let drag { Task { scroll.scrollTo(drag.id) } }
                }
        }
        .frame(height: Self.tabHeight)
    }

    // By their bottoms: centering would lift the selected tab off the rule.
    private var tabs: some View {
        HStack(alignment: .bottom, spacing: Self.spacing) {
            ForEach(workspace.openTabs) { tab in
                DocumentTabItem(
                    workspace: workspace,
                    tab: tab,
                    isSelected: tab.id == workspace.activeTab.id && workspace.gitView == nil,
                    select: { workspace.select(tab) },
                    rename: { workspace.saveOrRename(tab) },
                    close: { workspace.close(tab) }
                )
                .id(tab.id)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.width
                } action: {
                    widths[tab.id] = $0
                }
                .offset(x: offset(of: tab))
                .zIndex(drag?.id == tab.id ? 1 : 0)
                .simultaneousGesture(reordering(tab), isEnabled: workspace.renaming == nil)
            }
            if workspace.gitTab != nil {
                GitTabItem(workspace: workspace)
            }
        }
        .coordinateSpace(.named(Self.row))
    }

    private func width(of tab: DocumentTab) -> CGFloat { widths[tab.id] ?? 0 }

    /// Where a tab is laid out, from the start of the row.
    private func place(of tab: DocumentTab) -> CGFloat {
        workspace.openTabs.prefix { $0.id != tab.id }.reduce(0) { $0 + width(of: $1) + Self.spacing }
    }

    /// How far a dragged tab is from its place, so that it stays under the pointer
    /// without leaving the row.
    private func offset(of tab: DocumentTab) -> CGFloat {
        guard let drag, drag.id == tab.id else { return 0 }
        let tabs = workspace.openTabs
        let row = tabs.reduce(-Self.spacing) { $0 + width(of: $1) + Self.spacing }
        let held = min(max(drag.pointer - drag.grip, 0), row - width(of: tab))
        return held - place(of: tab)
    }

    private func reordering(_ tab: DocumentTab) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.row))
            .onChanged { value in
                if drag?.id != tab.id {
                    let grip = value.startLocation.x - place(of: tab)
                    drag = Drag(id: tab.id, grip: grip, pointer: value.location.x)
                    workspace.select(tab)
                }
                guard let grip = drag?.grip else { return }
                drag?.pointer = value.location.x
                // It goes after each of the others whose middle its own middle has
                // passed, with the others placed as they would be without it.
                let middle = value.location.x - grip + width(of: tab) / 2
                var start: CGFloat = 0
                var index = 0
                for other in workspace.openTabs where other.id != tab.id {
                    // Past the middle of the gap it would open before this one.
                    guard middle > start + (width(of: other) + width(of: tab)) / 2 else { break }
                    start += width(of: other) + Self.spacing
                    index += 1
                }
                workspace.move(tab, to: index)
            }
            .onEnded { _ in drag = nil }
    }
}
