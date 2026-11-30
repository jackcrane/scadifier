import SwiftUI

/// Left column of the main window: a tab bar over the selected panel.
struct SidebarView: View {
    @Binding var selection: SidebarTab
    let outline: OutlineModel
    let editor: EditorController
    let agent: AgentModel
    /// The window's files, for its project.
    var workspace: Workspace?
    /// Brings the editor into the window, for a click that goes to a line.
    var showEditor: () -> Void = {}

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
                    isActive: selection == .ai && agent.account.isLoggedIn && !agent.isLocked
                )
            )
            .focusedSceneValue(\.sidebarTab, $selection)
    }

    @ViewBuilder private var panel: some View {
        switch selection {
        case .outline:
            if let workspace, let project = workspace.project {
                ProjectOutlineView(workspace: workspace, project: project)
                    // Another project, another view of it.
                    .id(project.root)
            } else if workspace?.hasOpenFile == false {
                OutlineEmptyState(
                    symbol: "list.bullet.indent",
                    title: "No File Open",
                    message: "Open a file to see its outline."
                )
            } else {
                OutlineSidebarView(
                    outline: outline,
                    footer: workspace.map { ConvertToProjectBar(workspace: $0) }
                )
            }
        case .errors:
            ErrorsSidebarView(status: editor.status, isFixDisabled: agent.isRunning) { problem in
                guard problem.range != nil else {
                    workspace?.show(problem)
                    return
                }
                showEditor()
                editor.select(problem)
            } fix: { problems in
                selection = .ai
                Task { await agent.askToFix(problems) }
            }
        case .logs:
            LogsSidebarView(status: editor.status) { line in
                showEditor()
                editor.jump(toLine: line)
            }
        case .git: GitSidebarView(workspace: workspace)
        case .ai: AISidebarView(model: agent)
        }
    }
}

#Preview {
    let editor = EditorController(text: SampleDocument.text)
    return SidebarView(
        selection: .constant(.outline),
        outline: editor.outline,
        editor: editor,
        agent: AgentModel(project: editor)
    )
    .frame(width: 220, height: 400)
}
