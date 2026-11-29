import SwiftUI

/// Root view of the main window: sidebar, editor pane, and viewer pane, left to right.
struct MainView: View {
    @State private var workspace = Workspace()
    @AppStorage(PreferenceKey.compilerPath) private var compilerPath = ""
    @AppStorage(PreferenceKey.tabSize) private var tabSize = TabSize.standard
    /// Where the panes are across the window, which the tabs above them follow.
    @State private var detail = CGRect(x: 220, y: 0, width: 600, height: 0)

    var body: some View {
        NavigationSplitView(columnVisibility: Bindable(workspace).columns) {
            SidebarView(outline: tab.editor.outline, agent: workspace.agent)
                // Wide enough to hold a conversation.
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 520)
                // Beside the tabs instead; any toolbar item makes the title bar taller.
                .toolbar(removing: .sidebarToggle)
        } detail: {
            // The rule between the title bar and the panes comes with the tabs.
            SplitPanes {
                // Each file has its own views, swapped whole.
                EditorPane(controller: tab.editor)
                    .id(tab.id)
            } trailing: {
                ViewerPane(viewer: tab.viewer)
                    .id(tab.id)
            }
            // No title or buttons in the title bar: any would make it taller.
            .toolbar(removing: .title)
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .global)
            } action: {
                detail = $0
            }
        }
        .frame(minWidth: 820, minHeight: 450)
        .focusedSceneValue(\.viewer, tab.viewer)
        .focusedSceneValue(\.viewport, tab.viewer.view)
        .background(
            WindowGuard(
                workspace: workspace,
                isEdited: workspace.hasUnsavedChanges,
                // With the sidebar away, they start after the window's own buttons.
                tabsWidth: max(0, detail.maxX - max(detail.minX, 78))
            )
        )
        .onChange(of: tabSize, initial: true) {
            workspace.use(tabSize: tabSize)
        }
        .onChange(of: compilerPath, initial: true) {
            workspace.loadCompiler()
        }
    }

    private var tab: DocumentTab { workspace.activeTab }
}

#Preview {
    MainView()
}
