import AppKit
import SwiftUI

/// Everything the palette offers for one window, as things stand when it opens.
/// Add new commands here as well as to the menus.
struct CommandCatalog {
    let workspace: Workspace
    let sidebarTab: Binding<SidebarTab>
    let columnVisibility: Binding<NavigationSplitViewVisibility>
    let openWindow: OpenWindowAction
    let openSettings: OpenSettingsAction

    private var tab: DocumentTab { workspace.activeTab }
    private var editor: EditorController { tab.editor }
    private var viewer: ViewerModel { tab.viewer }

    var commands: [PaletteCommand] {
        // What acts on a file is offered only with one open.
        let onFile = workspace.hasOpenFile ? viewportCommands + evaluateCommands + editorCommands : []
        return sidebarCommands + layoutCommands + fileCommands + onFile + gitCommands + assistantCommands
            + appCommands + namedCommands
    }

    // MARK: Sidebar

    private var sidebarCommands: [PaletteCommand] {
        let keywords: [SidebarTab: String] = [
            .outline: "overview structure symbols",
            .errors: "warnings problems diagnostics",
            .logs: "echo output console",
            .git: "source control version",
            .ai: "agent agents assistant chat",
        ]
        let isHidden = columnVisibility.wrappedValue == .detailOnly
        let tabs = SidebarTab.allCases.map { item in
            command(
                "sidebar.\(item.rawValue)",
                String(localized: "Show \(item == .ai ? "AI Assistant" : item.title)"),
                "Sidebar",
                keywords: "switch to panel tab \(keywords[item] ?? "")",
                shortcut: item == .ai ? "⇧⌘A" : "",
                isOn: !isHidden && sidebarTab.wrappedValue == item
            ) {
                sidebarTab.wrappedValue = item
                columnVisibility.wrappedValue = .all
            }
        }
        return tabs + [
            command(
                "sidebar.toggle",
                isHidden ? String(localized: "Show Sidebar") : String(localized: "Hide Sidebar"),
                "Sidebar",
                keywords: "toggle",
                shortcut: "⌃⌘S"
            ) {
                columnVisibility.wrappedValue = isHidden ? .all : .detailOnly
            }
        ]
    }

    // MARK: Layout

    private var layoutCommands: [PaletteCommand] {
        PaneLayout.allCases.map { layout in
            command(
                "layout.\(layout.rawValue)",
                layout.title,
                "Layout",
                keywords: "show hide panes split code preview",
                isOn: workspace.layout == layout
            ) {
                workspace.layout = layout
            }
        }
    }

    // MARK: Files

    private var fileCommands: [PaletteCommand] {
        var result = [
            command("file.new", "New Tab", "File", keywords: "new file document", shortcut: "⌘N") {
                workspace.newDocument()
            },
            command("file.newWindow", "New Window", "File", shortcut: "⇧⌘N") {
                openWindow(id: Workspace.windowID)
            },
            command("file.open", "Open…", "File", shortcut: "⌘O") {
                for url in Workspace.chooseFiles() { workspace.open(url) }
            },
            command("file.newProject", "New Project…", "File", keywords: "folder create") {
                if let folder = Workspace.chooseNewProject() { workspace.openNewProject(folder) }
            },
            command("file.welcome", "Show Welcome Window", "File", keywords: "recent start") {
                openWindow(id: WelcomeScene.id)
            },
            command("file.openFolder", "Open Folder…", "File", keywords: "project", shortcut: "⇧⌘O") {
                if let url = Workspace.chooseFolder() { workspace.open(url) }
            },
        ]
        if workspace.hasOpenFile, workspace.project == nil {
            result.append(
                command("file.convert", "Convert to Project…", "File", keywords: "folder create") {
                    workspace.convertToProject()
                }
            )
        }
        if workspace.project != nil {
            result.append(
                command("file.closeFolder", "Close Folder", "File", keywords: "project") {
                    workspace.closeProject()
                }
            )
        }
        if workspace.hasOpenFile, tab.url != nil {
            result.append(command("file.rename", "Rename…", "File") { workspace.saveOrRename(tab) })
        }
        if workspace.hasOpenFile {
            result += [
                command("file.save", "Save", "File", shortcut: "⌘S") { workspace.save(tab) },
                command("file.saveAs", "Save As…", "File", shortcut: "⇧⌘S") { workspace.saveAs(tab) },
                command(
                    "file.print",
                    "Print…",
                    "File",
                    keywords: "pdf drawing views export 3d bambu",
                    shortcut: "⌘P"
                ) {
                    PrintJob.run(for: workspace)
                },
                command("file.bambu", "3D Print with Bambu Studio", "File", keywords: "slice stl export") {
                    PrintJob.run(for: workspace, startsPrinting: true)
                },
                command("file.close", "Close Tab", "File", keywords: "file", shortcut: "⌘W") {
                    if workspace.gitView != nil { workspace.closeGitTab() } else { workspace.close(tab) }
                },
            ]
        }
        result.append(
            command("file.closeWindow", "Close Window", "File", shortcut: "⇧⌘W") {
                workspace.window?.performClose(nil)
            }
        )
        if workspace.tabs.count > 1 {
            result += [
                command("file.next", "Show Next File", "File", keywords: "tab", shortcut: "⌃⇥") {
                    workspace.selectNeighbor(1)
                },
                command("file.previous", "Show Previous File", "File", keywords: "tab", shortcut: "⌃⇧⇥") {
                    workspace.selectNeighbor(-1)
                },
                command("file.moveLeft", "Move Tab Left", "File", keywords: "reorder order") {
                    workspace.moveActiveTab(by: -1)
                },
                command("file.moveRight", "Move Tab Right", "File", keywords: "reorder order") {
                    workspace.moveActiveTab(by: 1)
                },
            ]
        }
        if !RecentFiles.shared.entries.isEmpty {
            result.append(
                command("file.clearRecent", "Clear Recent Files", "File") { RecentFiles.shared.clear() }
            )
        }
        return result
    }

    // MARK: Git

    private var gitCommands: [PaletteCommand] {
        guard let git = workspace.git else { return [] }
        func entry(
            _ id: String,
            _ title: String,
            _ keywords: String = "",
            searchOnly: Bool = false,
            run: @escaping () -> Void
        ) -> PaletteCommand {
            var result = command("git.\(id)", title, "Git", keywords: "source control \(keywords)") {
                // The panel shows how it went.
                sidebarTab.wrappedValue = .git
                columnVisibility.wrappedValue = .all
                run()
            }
            result.isSearchOnly = searchOnly
            return result
        }
        if git.state == .noRepository {
            return [
                entry("init", String(localized: "Initialize Repository"), "init create version") {
                    workspace.gitInitialize()
                }
            ]
        }
        guard let snapshot = git.snapshot, !git.isBusy else { return [] }
        // What rewrites files waits for the assistant, and for a merge to be over.
        let canChange = workspace.canChangeFilesWithGit && snapshot.operation == nil
        var result = [
            entry("changes", String(localized: "Show Changes"), "diff compare") {
                workspace.gitView = .changes(path: nil)
            },
            entry("history", String(localized: "Show History"), "log graph commits") {
                workspace.gitView = .history(commit: nil)
            },
        ]
        for (isVisual, title) in [
            (true, String(localized: "Compare Visually")), (false, String(localized: "Compare Code")),
        ] {
            result.append(
                entry(isVisual ? "visual" : "code", title, "diff changes 3d model") {
                    if let tab = workspace.gitTab {
                        workspace.gitView = tab
                    } else {
                        workspace.gitView = .changes(path: nil)
                    }
                    // After opening, which picks one of its own.
                    workspace.gitComparesVisually = isVisual
                }
            )
        }
        if workspace.gitTab != nil {
            result.append(
                entry("close", String(localized: "Close Git Tab"), "done back editor diff history") {
                    workspace.closeGitTab()
                }
            )
        }
        if !snapshot.conflicts.isEmpty {
            result.append(
                entry("resolve", String(localized: "Resolve Conflicts"), "merge fix settle") {
                    workspace.gitView = .conflicts(path: nil)
                }
            )
        }
        for change in snapshot.changes {
            result.append(
                entry(
                    "diff.\(change.path)",
                    String(localized: "Show Changes in \(change.path)"),
                    "diff compare",
                    searchOnly: true
                ) { workspace.gitView = .changes(path: change.path) }
            )
        }
        if workspace.canCommit {
            result.append(entry("commit", String(localized: "Commit"), "⌘↩") { workspace.gitCommit() })
            if snapshot.remote != nil {
                result += [
                    entry("commitPush", String(localized: "Commit & Push")) {
                        workspace.gitCommit(then: .push)
                    },
                    entry("commitSync", String(localized: "Commit & Sync")) {
                        workspace.gitCommit(then: .sync)
                    },
                ]
            }
        }
        if !snapshot.unstagedChanges.isEmpty {
            result.append(
                entry("stageAll", String(localized: "Stage All Changes"), "add") {
                    workspace.gitStage(snapshot.unstagedChanges)
                }
            )
        }
        if !snapshot.stagedChanges.isEmpty {
            result.append(
                entry("unstageAll", String(localized: "Unstage All Changes"), "reset") {
                    workspace.gitUnstage(snapshot.stagedChanges)
                }
            )
        }
        if canChange {
            result.append(
                entry("newBranch", String(localized: "New Branch…"), "create") { workspace.gitNewBranch() }
            )
            for branch in snapshot.branches where branch.name != snapshot.branch || branch.isRemote {
                result.append(
                    entry(
                        "switch.\(branch.id)",
                        String(localized: "Switch to \(branch.name)"),
                        "checkout branch",
                        searchOnly: true
                    ) { workspace.gitSwitch(to: branch) }
                )
                if !snapshot.commits.isEmpty {
                    result.append(
                        entry(
                            "merge.\(branch.id)",
                            String(localized: "Merge \(branch.name)"),
                            "branch",
                            searchOnly: true
                        ) { workspace.gitMerge(branch.name) }
                    )
                }
            }
        }
        if case .merge = snapshot.operation, workspace.canChangeFilesWithGit {
            result.append(
                entry("abort", String(localized: "Abort Merge"), "cancel conflicts") {
                    workspace.gitAbortMerge()
                }
            )
        }
        guard let remote = snapshot.remote else {
            result.append(
                entry("addRemote", String(localized: "Add Remote…"), "github") { workspace.gitAddRemote() }
            )
            return result
        }
        result += [
            entry("fetch", String(localized: "Fetch")) { workspace.gitFetch() },
            entry("removeRemote", String(localized: "Remove Remote…")) { workspace.gitRemoveRemote(remote) },
        ]
        if canChange {
            result.append(entry("pull", String(localized: "Pull"), "download") { workspace.gitPull() })
        }
        if !snapshot.commits.isEmpty {
            result.append(entry("push", String(localized: "Push"), "upload") { workspace.gitPush() })
            if canChange {
                result.append(entry("sync", String(localized: "Sync"), "pull push") { workspace.gitSync() })
            }
        }
        return result
    }

    // MARK: Viewport

    private var viewportCommands: [PaletteCommand] {
        var result = [
            command("view.render", "Render", "Viewport", keywords: "refresh reload", shortcut: "⌘R") {
                viewer.render()
            },
            toggle("view.auto", "Render Automatically", "Viewport", \.rendersAutomatically),
        ]
        // The camera holds still while marking up.
        if viewer.isMarkingUp {
            result.append(command("view.markupDone", "Finish Markup", "Viewport") { viewer.finishMarkup() })
        } else {
            result += [
                command("view.fit", "Zoom to Fit", "Viewport", shortcut: "⌘0") { viewer.zoomToFit() },
                toggle("view.ortho", "Orthographic", "Viewport", \.isOrthographic, "ortho perspective"),
                toggle("view.grid", "Grid and Axes", "Viewport", \.showsGrid),
                toggle("view.dimensions", "Dimensions", "Viewport", \.showsDimensions, "measurements sizes"),
                command("view.markup", "Mark Up the Model", "Viewport", keywords: "draw pen annotate") {
                    viewer.isMarkingUp = true
                },
            ]
        }
        if viewer.hasMarkup {
            result.append(command("view.markupClear", "Clear Markup", "Viewport") { viewer.clearMarkup() })
        }
        result += RenderStyle.allCases.enumerated().map { index, style in
            command(
                "style.\(style.rawValue)",
                style.name,
                "Render Style",
                keywords: "rendering mode",
                shortcut: "⌥⌘\(index + 1)",
                isOn: viewer.style == style
            ) {
                viewer.style = style
            }
        }
        if !viewer.isMarkingUp {
            result += OrbitCamera.Preset.allCases.enumerated().map { index, preset in
                command(
                    "camera.\(preset.rawValue)",
                    String(localized: "\(preset.rawValue) View"),
                    "Viewport",
                    keywords: "camera look",
                    shortcut: "⌘\(index + 1)"
                ) {
                    viewer.look(preset)
                }
            }
        }
        return result
    }

    private var evaluateCommands: [PaletteCommand] {
        [
            command("evaluate.thickness", "Wall Thickness", "Evaluate", keywords: "check analyze section") {
                openWindow(
                    id: WallThicknessWindow.id,
                    value: WallThicknessRequest(source: viewer.source(), directory: viewer.directory)
                )
            }
        ]
    }

    // MARK: Editor

    private var editorCommands: [PaletteCommand] {
        var result: [PaletteCommand] = []
        if editor.status.errorCount > 0 {
            result.append(
                command("editor.nextError", "Go to Next Error", "Editor") {
                    editor.selectNextDiagnostic(.error)
                }
            )
        }
        if editor.status.warningCount > 0 {
            result.append(
                command("editor.nextWarning", "Go to Next Warning", "Editor") {
                    editor.selectNextDiagnostic(.warning)
                }
            )
        }
        if let number = editor.echoCall(at: editor.textView.selectedRange().location) {
            result.append(
                command("editor.showLog", "Show This echo() in Logs", "Editor", keywords: "output reveal") {
                    editor.status.logReveal = LogReveal(number: number)
                }
            )
        }
        result += [
            command(
                "editor.textLarger",
                "Increase Text Size",
                "Editor",
                keywords: "font bigger zoom in",
                shortcut: "⌘+"
            ) {
                TextSize.change(by: 1)
            },
            command(
                "editor.textSmaller",
                "Decrease Text Size",
                "Editor",
                keywords: "font zoom out",
                shortcut: "⌘−"
            ) {
                TextSize.change(by: -1)
            },
            edit("editor.comment", "Toggle Comment", shortcut: "⌘/") { $0.toggleLineComment(nil) },
            edit("editor.right", "Shift Right", keywords: "indent", shortcut: "⌘]") {
                $0.shiftLinesRight(nil)
            },
            edit("editor.left", "Shift Left", keywords: "outdent unindent", shortcut: "⌘[") {
                $0.shiftLinesLeft(nil)
            },
            edit("editor.up", "Move Line Up", shortcut: "⌥↑") { $0.moveSelectedLinesUp(nil) },
            edit("editor.down", "Move Line Down", shortcut: "⌥↓") { $0.moveSelectedLinesDown(nil) },
            edit("editor.complete", "Show Completions", keywords: "autocomplete", shortcut: "⌃Space") { _ in
                editor.requestCompletions(explicitly: true)
            },
            edit("editor.fold", "Toggle Fold on Current Line", keywords: "collapse expand") { view in
                editor.toggleFold(onLine: editor.lines.line(at: view.selectedRange().location))
            },
            edit("editor.highlight", "Toggle Highlight on Current Line", keywords: "mark # debug") { view in
                editor.toggleHighlight(onLine: editor.lines.line(at: view.selectedRange().location))
            },
            find("editor.find", "Find…", .showFindInterface),
            find("editor.replace", "Find and Replace…", .showReplaceInterface),
            edit("editor.undo", "Undo", shortcut: "⌘Z") { $0.undoManager?.undo() },
            edit("editor.redo", "Redo", shortcut: "⇧⌘Z") { $0.undoManager?.redo() },
        ]
        return result
    }

    // MARK: Assistant and app

    private var assistantCommands: [PaletteCommand] {
        let agent = workspace.agent
        var result: [PaletteCommand] = []
        if agent.isRunning {
            result.append(command("agent.stop", "Stop Current Run", "Assistant") { agent.stop() })
        } else {
            result.append(
                command("agent.new", "New Chat", "Assistant", keywords: "agent conversation") {
                    sidebarTab.wrappedValue = .ai
                    columnVisibility.wrappedValue = .all
                    agent.newChat()
                }
            )
        }
        let problems = editor.status.problems
        if !agent.isRunning, !problems.isEmpty {
            result.append(
                command("agent.fix", "Fix Problems with AI", "Assistant", keywords: "errors warnings agent") {
                    sidebarTab.wrappedValue = .ai
                    columnVisibility.wrappedValue = .all
                    Task { await agent.askToFix(problems) }
                }
            )
        }
        if let note = agent.usageLimitNoteID, agent.canActOnUsageLimit(note) {
            result.append(
                command("agent.topUp", "Increase Usage Limit", "Assistant", keywords: "quota top up") {
                    sidebarTab.wrappedValue = .ai
                    columnVisibility.wrappedValue = .all
                    agent.isIncreasingLimit = true
                }
            )
            result.append(
                command("agent.sendAgain", "Send Again", "Assistant", keywords: "retry usage limit") {
                    sidebarTab.wrappedValue = .ai
                    columnVisibility.wrappedValue = .all
                    agent.sendAgain()
                }
            )
        }
        if agent.canUndoRun {
            result.append(command("agent.undo", "Undo Last Run", "Assistant") { agent.undoRun() })
        }
        return result
    }

    private var appCommands: [PaletteCommand] {
        let current =
            UserDefaults.standard.string(forKey: PreferenceKey.appearance)
            .flatMap(AppAppearance.init) ?? .system
        let appearances = AppAppearance.allCases.map { appearance in
            command(
                "appearance.\(appearance.rawValue)",
                String(localized: appearance.title),
                "Appearance",
                keywords: "theme mode",
                isOn: current == appearance
            ) {
                UserDefaults.standard.set(appearance.rawValue, forKey: PreferenceKey.appearance)
            }
        }
        return appearances + [
            command(
                "app.settings",
                "Settings…",
                "Scadifier",
                keywords: "preferences compiler account tab width assistant usage subscribe billing",
                shortcut: "⌘,"
            ) {
                openSettings()
            }
        ]
    }

    // MARK: Names

    /// Open files, recent files and the file's own definitions, found by typing.
    private var namedCommands: [PaletteCommand] {
        var result = workspace.tabs.filter { $0.id != tab.id }.map { other in
            PaletteCommand(
                id: "tab.\(other.id)",
                title: other.name,
                category: String(localized: "Switch to File"),
                keywords: "tab",
                isSearchOnly: true
            ) {
                workspace.select(other)
            }
        }
        result += RecentFiles.shared.entries.map { entry in
            PaletteCommand(
                id: "recent.\(entry.path)",
                title: entry.url.lastPathComponent,
                category: String(localized: "Open Recent"),
                isSearchOnly: true
            ) {
                workspace.open(recent: entry)
            }
        }
        result += projectFiles(in: workspace.project?.items ?? [])
        return result + symbols(in: workspace.hasOpenFile ? editor.outline.items ?? [] : [])
    }

    private func projectFiles(in items: [OutlineItem]) -> [PaletteCommand] {
        items.flatMap { item -> [PaletteCommand] in
            if item.kind == .folder { return projectFiles(in: item.children) }
            return [
                PaletteCommand(
                    id: "project.\(item.id)",
                    title: item.name,
                    category: String(localized: "Go to File"),
                    keywords: "project",
                    isSearchOnly: true
                ) {
                    workspace.show(item)
                }
            ]
        }
    }

    private func symbols(in items: [OutlineItem]) -> [PaletteCommand] {
        items.flatMap { item -> [PaletteCommand] in
            let inner = symbols(in: item.children)
            switch item.kind {
            case .module, .function, .variable, .section:
                let found = PaletteCommand(
                    id: "symbol.\(item.id)",
                    title: item.name,
                    category: String(localized: "Go to Symbol"),
                    keywords: item.kind.rawValue,
                    isSearchOnly: true
                ) {
                    workspace.showEditor()
                    editor.jump(to: item)
                }
                return [found] + inner
            case .file, .shape, .control, .folder, .document:
                return inner
            }
        }
    }

    // MARK: Making commands

    private func command(
        _ id: String,
        _ title: String.LocalizationValue,
        _ category: String.LocalizationValue,
        keywords: String = "",
        shortcut: String = "",
        isOn: Bool = false,
        run: @escaping () -> Void
    ) -> PaletteCommand {
        command(
            id,
            String(localized: title),
            category,
            keywords: keywords,
            shortcut: shortcut,
            isOn: isOn,
            run: run
        )
    }

    /// For a title already in the user's language.
    @_disfavoredOverload
    private func command(
        _ id: String,
        _ title: String,
        _ category: String.LocalizationValue,
        keywords: String = "",
        shortcut: String = "",
        isOn: Bool = false,
        run: @escaping () -> Void
    ) -> PaletteCommand {
        PaletteCommand(
            id: id,
            title: title,
            category: String(localized: category),
            keywords: keywords,
            shortcut: shortcut,
            isOn: isOn,
            run: run
        )
    }

    private func toggle(
        _ id: String,
        _ title: String.LocalizationValue,
        _ category: String.LocalizationValue,
        _ path: ReferenceWritableKeyPath<ViewerModel, Bool>,
        _ keywords: String = ""
    ) -> PaletteCommand {
        let viewer = viewer
        return command(id, title, category, keywords: "toggle \(keywords)", isOn: viewer[keyPath: path]) {
            viewer[keyPath: path].toggle()
        }
    }

    /// A command on the code, which takes the keyboard back to it first.
    private func edit(
        _ id: String,
        _ title: String.LocalizationValue,
        keywords: String = "",
        shortcut: String = "",
        action: @escaping (CodeTextView) -> Void
    ) -> PaletteCommand {
        let view = editor.textView
        return command(id, title, "Editor", keywords: keywords, shortcut: shortcut) {
            workspace.showEditor()
            view.window?.makeFirstResponder(view)
            action(view)
        }
    }

    private func find(
        _ id: String,
        _ title: String.LocalizationValue,
        _ action: NSTextFinder.Action
    ) -> PaletteCommand {
        edit(id, title, keywords: "search") { view in
            // The finder reads what to do from its sender's tag.
            let sender = NSMenuItem()
            sender.tag = action.rawValue
            view.performTextFinderAction(sender)
        }
    }
}
