import SwiftUI

/// Root view of the main window: sidebar, editor pane, and viewer pane, left to right.
struct MainView: View {
    @State private var workspace = Workspace()
    @AppStorage(PreferenceKey.compilerPath) private var compilerPath = ""
    @AppStorage(PreferenceKey.tabSize) private var tabSize = TabSize.standard

    var body: some View {
        NavigationSplitView {
            SidebarView(outline: workspace.editor.outline, agent: workspace.agent)
                // Wide enough to hold a conversation.
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 520)
        } detail: {
            VStack(spacing: 0) {
                // Between the title bar and the panes, always.
                Hairline()
                SplitPanes {
                    EditorPane(controller: workspace.editor)
                } trailing: {
                    ViewerPane(viewer: workspace.viewer)
                }
            }
            // Takes the title bar's own line with it, which came and went and doubled ours.
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        }
        .frame(minWidth: 820, minHeight: 450)
        .focusedSceneValue(\.viewer, workspace.viewer)
        .focusedSceneValue(\.viewport, workspace.viewer.view)
        .onChange(of: tabSize, initial: true) {
            workspace.editor.tabSize = tabSize
        }
        .onChange(of: compilerPath, initial: true) {
            workspace.loadCompiler()
        }
    }
}

#Preview {
    MainView()
}
