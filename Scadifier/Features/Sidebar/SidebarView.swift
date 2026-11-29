import SwiftUI

/// Left column of the main window: a tab bar over the selected panel.
struct SidebarView: View {
    let outline: OutlineModel
    let agent: AgentModel
    // Each window remembers its own tab.
    @SceneStorage("sidebarTab") private var selection = SidebarTab.outline

    var body: some View {
        panel
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // The same gray behind every tab, and behind the bar above them.
            .background { Color.sidebarGray.ignoresSafeArea() }
            // Ours is the only glass.
            .withoutScrollEdgeEffect()
            // Over the panel rather than above it, so what scrolls shows through.
            .safeAreaInset(edge: .top, spacing: 0) {
                // One pane of glass for the tabs and what belongs under them.
                VStack(spacing: 0) {
                    SidebarTabBar(selection: $selection)
                    if selection == .ai, agent.account.isLoggedIn {
                        AgentHeaderView(model: agent)
                    }
                }
                .frostedBar(.top)
            }
            .modifier(
                AttachmentDrop(
                    model: agent,
                    isActive: selection == .ai && agent.account.isLoggedIn && !agent.isFromOtherFile
                )
            )
            .focusedSceneValue(\.sidebarTab, $selection)
    }

    @ViewBuilder private var panel: some View {
        switch selection {
        case .outline: OutlineSidebarView(outline: outline)
        case .errors: ErrorsSidebarView()
        case .logs: LogsSidebarView()
        case .git: GitSidebarView()
        case .ai: AISidebarView(model: agent)
        }
    }
}

#Preview {
    SidebarView(
        outline: OutlineModel(),
        agent: AgentModel(project: EditorController(text: SampleDocument.text))
    )
    .frame(width: 220, height: 400)
}
