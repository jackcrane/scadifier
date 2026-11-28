import SwiftUI

/// Left column of the main window: a tab bar over the selected panel.
struct SidebarView: View {
    let outline: OutlineModel
    // Each window remembers its own tab.
    @SceneStorage("sidebarTab") private var selection = SidebarTab.outline

    var body: some View {
        VStack(spacing: 0) {
            SidebarTabBar(selection: $selection)
            panel
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder private var panel: some View {
        switch selection {
        case .outline: OutlineSidebarView(outline: outline)
        case .errors: ErrorsSidebarView()
        case .logs: LogsSidebarView()
        case .git: GitSidebarView()
        }
    }
}

#Preview {
    SidebarView(outline: OutlineModel())
        .frame(width: 220, height: 400)
}
