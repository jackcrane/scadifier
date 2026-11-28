import SwiftUI

/// Left column of the main window: a tab bar over the selected panel.
struct SidebarView: View {
    // Each window remembers its own tab.
    @SceneStorage("sidebarTab") private var selection = SidebarTab.outline

    var body: some View {
        VStack(spacing: 0) {
            SidebarTabBar(selection: $selection)
            panel
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 12)
        }
    }

    @ViewBuilder private var panel: some View {
        switch selection {
        case .outline: OutlineSidebarView()
        case .errors: ErrorsSidebarView()
        case .logs: LogsSidebarView()
        case .git: GitSidebarView()
        }
    }
}

#Preview {
    SidebarView()
        .frame(width: 220, height: 400)
}
