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
            // Over the panel rather than above it, so what scrolls shows through.
            .safeAreaInset(edge: .top, spacing: 0) {
                SidebarTabBar(selection: $selection)
                    .frostedBar(.top)
            }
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
