import SwiftUI

/// Root view of the main window: sidebar, editor pane, and viewer pane, left to right.
struct MainView: View {
    @State private var workspace = Workspace()
    @State private var palette = CommandPalette()
    @State private var columnVisibility = NavigationSplitViewVisibility.automatic
    // Each window remembers its own tab.
    @SceneStorage("sidebarTab") private var sidebarTab = SidebarTab.outline
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openSettings) private var openSettings
    @AppStorage(PreferenceKey.compilerPath) private var compilerPath = ""
    @AppStorage(PreferenceKey.tabSize) private var tabSize = TabSize.standard
    @AppStorage(PreferenceKey.textSize) private var textSize = TextSize.standard
    /// Where the panes are across the window, which the tabs above them follow.
    @State private var detail = CGRect(x: 220, y: 0, width: 600, height: 0)

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(
                selection: $sidebarTab,
                outline: tab.editor.outline,
                editor: tab.editor,
                agent: workspace.agent,
                workspace: workspace,
                showEditor: workspace.showEditor
            )
            // Wide enough to hold a conversation.
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 520)
        } detail: {
            // The rule between the title bar and the panes comes with the tabs.
            Group {
                if let selection = workspace.gitView, let git = workspace.git {
                    GitDetailView(workspace: workspace, git: git, selection: selection)
                } else if workspace.hasOpenFile {
                    SplitPanes(
                        showsLeading: workspace.layout.showsEditor,
                        showsTrailing: workspace.layout.showsViewer
                    ) {
                        // Each file has its own views, swapped whole.
                        EditorPane(controller: tab.editor)
                            .id(tab.id)
                    } trailing: {
                        ViewerPane(viewer: tab.viewer)
                            .id(tab.id)
                    }
                } else {
                    EmptyWorkspaceView(workspace: workspace)
                }
            }
            // Takes the title bar's own line with it, which came and went and doubled ours.
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .toolbar(removing: .title)
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .global)
            } action: {
                detail = $0
            }
        }
        .frame(minWidth: 820, minHeight: 450)
        .focusedSceneValue(\.viewer, showsViewer ? tab.viewer : nil)
        .focusedSceneValue(\.viewport, showsViewer ? tab.viewer.view : nil)
        .focusedSceneValue(\.commandPalette, palette)
        .onAppear {
            workspace.showAssistant = {
                sidebarTab = .ai
                columnVisibility = .all
            }
            // Something is being worked on, however it was reached.
            dismissWindow(id: WelcomeScene.id)
            palette.commands = {
                CommandCatalog(
                    workspace: workspace,
                    sidebarTab: $sidebarTab,
                    columnVisibility: $columnVisibility,
                    openWindow: openWindow,
                    openSettings: openSettings
                ).commands
            }
        }
        .background(
            WindowGuard(
                workspace: workspace,
                isEdited: workspace.hasUnsavedChanges,
                // With the sidebar away, they start after the window's own buttons.
                tabsWidth: max(0, detail.maxX - max(detail.minX, 150))
            )
        )
        .onChange(of: tab.editor.status.logReveal) {
            // Not for one already answered, seen again on coming back to its file.
            guard tab.editor.status.isRevealPending else { return }
            sidebarTab = .logs
            columnVisibility = .all
        }
        // A folder just opened is looked at first.
        .onChange(of: workspace.project?.root) {
            guard workspace.project != nil else { return }
            sidebarTab = .outline
            columnVisibility = .all
        }
        .onChange(of: tabSize, initial: true) {
            workspace.use(tabSize: tabSize)
        }
        .onChange(of: textSize, initial: true) {
            workspace.use(textSize: textSize)
        }
        .onChange(of: compilerPath, initial: true) {
            workspace.loadCompiler()
        }
    }

    private var tab: DocumentTab { workspace.activeTab }
    private var showsViewer: Bool { workspace.hasOpenFile && workspace.gitView == nil }
}

#Preview {
    MainView()
}
