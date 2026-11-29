import SwiftUI

/// Root view of the main window: sidebar, editor pane, and viewer pane, left to right.
struct MainView: View {
    @State private var workspace = Workspace()
    @AppStorage(PreferenceKey.compilerPath) private var compilerPath = ""
    @AppStorage(PreferenceKey.tabSize) private var tabSize = TabSize.standard
    @State private var detailWidth: CGFloat = 600

    var body: some View {
        NavigationSplitView {
            SidebarView(outline: tab.editor.outline, agent: workspace.agent)
                // Wide enough to hold a conversation.
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 520)
        } detail: {
            VStack(spacing: 0) {
                // Between the title bar and the panes, always.
                Hairline()
                SplitPanes {
                    // Each file has its own views, swapped whole.
                    EditorPane(controller: tab.editor)
                        .id(tab.id)
                } trailing: {
                    ViewerPane(viewer: tab.viewer)
                        .id(tab.id)
                }
            }
            // Takes the title bar's own line with it, which came and went and doubled ours.
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { detailWidth = $0 }
            .toolbar { tabToolbar }
        }
        .frame(minWidth: 820, minHeight: 450)
        .focusedSceneValue(\.viewer, tab.viewer)
        .focusedSceneValue(\.viewport, tab.viewer.view)
        .background(WindowGuard(workspace: workspace, isEdited: workspace.hasUnsavedChanges))
        .onChange(of: tabSize, initial: true) {
            workspace.use(tabSize: tabSize)
        }
        .onChange(of: compilerPath, initial: true) {
            workspace.loadCompiler()
        }
    }

    private var tab: DocumentTab { workspace.activeTab }

    /// The tabs fill the title bar over the panes, after the window's title.
    private var tabs: some View {
        DocumentTabBar(workspace: workspace)
            // A toolbar item cannot ask for the space left, so it is told.
            .frame(width: max(200, detailWidth - 150))
    }

    @ToolbarContentBuilder private var tabToolbar: some ToolbarContent {
        if #available(macOS 26.0, *) {
            ToolbarItem(placement: .principal) { tabs }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .principal) { tabs }
        }
    }
}

#Preview {
    MainView()
}
