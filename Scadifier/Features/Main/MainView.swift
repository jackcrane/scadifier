import SwiftUI

/// Root view of the main window: sidebar, editor pane, and viewer pane, left to right.
struct MainView: View {
    @State private var workspace = Workspace()
    @AppStorage(PreferenceKey.compilerPath) private var compilerPath = ""

    var body: some View {
        NavigationSplitView {
            SidebarView(outline: workspace.editor.outline)
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 320)
        } detail: {
            SplitPanes {
                EditorPane(controller: workspace.editor)
            } trailing: {
                ViewerPane(viewer: workspace.viewer)
            }
        }
        .frame(minWidth: 820, minHeight: 450)
        .focusedSceneValue(\.viewer, workspace.viewer)
        .onChange(of: compilerPath, initial: true) {
            workspace.loadCompiler()
        }
    }
}

#Preview {
    MainView()
}
