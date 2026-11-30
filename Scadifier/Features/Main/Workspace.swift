import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// What one window works on: its open files, and one assistant that follows
/// whichever of them is in front.
@Observable
final class Workspace {
    static let windowID = "main"

    /// Never empty: with no file open it holds a blank one that is not shown, so
    /// that there is always an editor behind the window.
    private(set) var tabs: [DocumentTab]
    /// `false` in a new window, and once the last tab is closed.
    private(set) var hasOpenFile = false
    private var activeID: UUID
    /// The name being typed in the outline or on a tab, if one is.
    var renaming: Renaming?
    /// Which panes the window shows. A new window starts as the last one was set.
    var layout =
        UserDefaults.standard.string(forKey: PreferenceKey.paneLayout)
        .flatMap(PaneLayout.init) ?? .both
    {
        didSet {
            UserDefaults.standard.set(layout.rawValue, forKey: PreferenceKey.paneLayout)
            // The keyboard is not to stay with a pane that has gone.
            if !layout.showsEditor { activeTab.editor.dismissPopups() }
        }
    }

    /// What the git tab holds, if there is one.
    private(set) var gitTab: GitViewSelection?
    /// Whether the git tab is the one in front.
    private var showsGitTab = false
    /// Whether the git tab compares models rather than code. Set afresh by whatever
    /// is opened, and by the user after that.
    var gitComparesVisually = false
    /// What is open has no solid that differs, so there is only its code to show.
    var gitHasOnlyCode = false

    /// Changes, history or conflicts shown in place of the editor and viewer.
    /// Setting one opens the git tab or brings it forward; `nil` leaves it for a
    /// file, without closing it.
    var gitView: GitViewSelection? {
        get { showsGitTab ? gitTab : nil }
        set {
            if let newValue {
                activeTab.editor.dismissPopups()
                if newValue != gitTab { gitHasOnlyCode = false }
                gitTab = newValue
                // A commit is looked at as a model, uncommitted changes as code.
                if case .history = newValue {
                    gitComparesVisually = true
                } else {
                    gitComparesVisually = false
                }
            }
            showsGitTab = newValue != nil
        }
    }

    /// Brings the git tab forward as it was left.
    func showGitTab() {
        guard gitTab != nil else { return }
        activeTab.editor.dismissPopups()
        showsGitTab = true
    }

    func closeGitTab() {
        showsGitTab = false
        gitTab = nil
    }

    /// Brings the assistant into view, for something that has just asked it for help.
    @ObservationIgnored var showAssistant: () -> Void = {}

    /// The folder open as a project, if one is.
    private(set) var project: ProjectModel?
    /// Projects since closed. Tabs may still need the sandbox's permission for
    /// their files, so it is kept until the window goes.
    @ObservationIgnored private var closedProjects: [ProjectModel] = []

    /// The window, once there is one.
    @ObservationIgnored private(set) weak var window: NSWindow?
    @ObservationIgnored private var compiler: (any CompilerBackend & ModelBackend)?
    @ObservationIgnored private var tabSize = TabSize.standard
    @ObservationIgnored private var textSize = TextSize.standard

    /// Windows now open, the frontmost last.
    private(set) static var all: [Workspace] = []
    /// Waiting for a window to be made.
    @ObservationIgnored static var pending: [(Workspace) -> Void] = []

    static var frontmost: Workspace? { all.last }
    /// The workspace of the key window, if that is a main window.
    static var key: Workspace? { all.first { $0.window != nil && $0.window === NSApp.keyWindow } }

    init() {
        let profiling = Workspace.profilingText()
        let first = DocumentTab(text: profiling ?? "")
        tabs = [first]
        activeID = first.id
        hasOpenFile = profiling != nil
    }

    var activeTab: DocumentTab { tabs.first { $0.id == activeID } ?? tabs[0] }
    /// The tabs to show.
    var openTabs: [DocumentTab] { hasOpenFile ? tabs : [] }
    var hasUnsavedChanges: Bool { tabs.contains(where: \.isEdited) }

    @ObservationIgnored private(set) lazy var agent: AgentModel = {
        let agent = AgentModel(project: activeTab.editor)
        follow(activeTab, with: agent)
        return agent
    }()

    /// Brings the editor back, for something that is about to act on it.
    func showEditor() {
        if gitView != nil {
            gitView = nil
            window?.contentView?.layoutSubtreeIfNeeded()
        }
        guard !layout.showsEditor else { return }
        layout = .both
        // The editor is to be in the window before it is acted on.
        window?.contentView?.layoutSubtreeIfNeeded()
    }

    // MARK: Settings

    /// Picks up the compiler chosen in Settings.
    func loadCompiler() {
        compiler = CompilerAccess.backend()
        for tab in tabs {
            tab.editor.compiler = compiler
            tab.viewer.backend = compiler
        }
    }

    func use(tabSize: Int) {
        self.tabSize = tabSize
        for tab in tabs {
            tab.editor.tabSize = tabSize
        }
    }

    func use(textSize: Int) {
        self.textSize = TextSize.clamped(textSize)
        for tab in tabs {
            tab.editor.textSize = self.textSize
        }
    }

    // MARK: Tabs

    func select(_ tab: DocumentTab) {
        gitView = nil
        guard tab.id != activeID else { return }
        activeTab.editor.dismissPopups()
        activeID = tab.id
        follow(tab, with: agent)
        if tab.isStale { tab.rebuild() }
    }

    /// The tab `offset` places along, wrapping around.
    func selectNeighbor(_ offset: Int) {
        guard let index = tabs.firstIndex(where: { $0.id == activeID }) else { return }
        guard gitTab != nil else {
            select(tabs[(index + offset + tabs.count) % tabs.count])
            return
        }
        // The git tab comes after the files.
        let count = openTabs.count + 1
        let current = gitView != nil ? count - 1 : index
        let next = ((current + offset) % count + count) % count
        if next == count - 1 { showGitTab() } else { select(tabs[next]) }
    }

    /// Puts a tab at `index` of the row, or at the nearest end of it.
    func move(_ tab: DocumentTab, to index: Int) {
        guard let from = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        let to = min(max(index, 0), tabs.count - 1)
        guard to != from else { return }
        tabs.insert(tabs.remove(at: from), at: to)
    }

    /// Moves the tab in front `offset` places along, stopping at the ends.
    func moveActiveTab(by offset: Int) {
        guard let index = tabs.firstIndex(where: { $0.id == activeID }) else { return }
        move(activeTab, to: index + offset)
    }

    func newDocument() {
        add(DocumentTab(untitledNumber: nextUntitledNumber()))
    }

    /// Closes a tab, asking first about unsaved changes. Closing the last leaves the
    /// window empty.
    func close(_ tab: DocumentTab) {
        guard hasOpenFile, confirmClosing(tab) else { return }
        discard(tab)
    }

    /// Closes a tab without asking about anything.
    func discard(_ tab: DocumentTab) {
        guard hasOpenFile, let index = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        // The assistant is not to go on working on a file out of sight for good.
        if agent.isWorking(on: tab) { agent.stop() }
        tab.editor.dismissPopups()
        tab.release()
        if tabs.count == 1 {
            let blank = DocumentTab()
            configure(blank)
            tabs = [blank]
            activeID = blank.id
            hasOpenFile = false
            follow(blank, with: agent)
            return
        }
        tabs.remove(at: index)
        if activeID == tab.id {
            let next = tabs[min(index, tabs.count - 1)]
            activeID = next.id
            follow(next, with: agent)
        }
    }

    private func add(_ tab: DocumentTab) {
        gitView = nil
        configure(tab)
        activeTab.editor.dismissPopups()
        // The blank one gives up its place.
        if hasOpenFile { tabs.append(tab) } else { tabs = [tab] }
        hasOpenFile = true
        activeID = tab.id
        follow(tab, with: agent)
    }

    private func configure(_ tab: DocumentTab) {
        tab.projectRoot = project?.root
        tab.editor.tabSize = tabSize
        tab.editor.textSize = textSize
        tab.editor.compiler = compiler
        tab.viewer.backend = compiler
        tab.editor.onOpenReference = { [weak self, weak tab] path in
            if let tab { self?.openReference(path, from: tab) }
        }
    }

    /// Opens, in a tab, the file an `include` or `use` in `tab` names.
    private func openReference(_ path: String, from tab: DocumentTab) {
        let url = tab.directory.map { URL(filePath: path, relativeTo: $0).standardizedFileURL }
        guard let url, FileManager.default.fileExists(atPath: url.path) else {
            let alert = NSAlert()
            alert.messageText = String(localized: "“\(path)” couldn't be found.")
            alert.informativeText = String(
                localized: "Open the folder holding your files to follow paths between them."
            )
            alert.runModal()
            return
        }
        open(url)
    }

    private func nextUntitledNumber() -> Int {
        let used = Set(openTabs.filter { $0.url == nil }.map(\.untitledNumber))
        return (1...).first { !used.contains($0) } ?? 1
    }

    /// Whether `url` is a file of the folder open as the project.
    func isInProject(_ url: URL?) -> Bool {
        guard let root = project?.root, let url else { return false }
        return ProjectReferences.covers(FileIdentity.path(of: root), FileIdentity.path(of: url))
    }

    private func follow(_ tab: DocumentTab, with agent: AgentModel) {
        let viewer = tab.viewer
        // In a project, a conversation is about the whole of it, whichever of its
        // files is in front.
        let identity = FileIdentity()
        let root = isInProject(tab.url) ? project?.root : nil
        agent.attach(
            project: WorkspaceAgentProject(workspace: self, tab: tab),
            fileID: hasOpenFile ? root.map(identity.id) ?? tab.fileID : nil,
            alsoAccepting: root.map { identity.ids(under: $0).union([tab.fileID]) } ?? [],
            viewer: viewer
        )
        // A different model altogether wants framing afresh.
        agent.onRewrite = { [weak viewer] in viewer?.fitNextRender() }
        viewer.isMarkupRequested = { [weak agent] in
            agent?.question?.name == "request_markup" && agent?.isFromOtherFile == false
        }
        viewer.sendRequestedMarkup = { [weak agent] in agent?.sendMarkup() }
    }

    /// Runs `action` on the frontmost window, making one first if there is none.
    static func inWindow(_ openWindow: OpenWindowAction, _ action: @escaping (Workspace) -> Void) {
        if let frontmost {
            frontmost.window?.makeKeyAndOrderFront(nil)
            action(frontmost)
        } else {
            pending.append(action)
            openWindow(id: windowID)
        }
    }

    // MARK: Projects

    private static let newProjectText = "cube(10);\n"

    /// Asks where a new project is to go and makes its folder; `nil` if the user
    /// cancels or it cannot be made.
    static func chooseNewProject() -> URL? {
        let panel = NSSavePanel()
        panel.title = String(localized: "New Project")
        panel.nameFieldLabel = String(localized: "Project Name:")
        panel.nameFieldStringValue = String(localized: "Untitled Project")
        panel.prompt = String(localized: "Create")
        guard panel.runModal() == .OK, let folder = panel.url else { return nil }
        do {
            // Never into, or over, something already there.
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            try Data(newProjectText.utf8).write(
                to: folder.appending(path: "main.scad"),
                options: .withoutOverwriting
            )
        } catch {
            report(error)
            return nil
        }
        return folder
    }

    /// Opens a project just made, with its first file in front.
    func openNewProject(_ folder: URL) {
        open(folder)
        open(folder.appending(path: "main.scad"))
    }

    /// Makes a folder for the file in front, moves the file into it, and opens the
    /// folder as the project. A file not saved yet becomes its `main.scad`.
    /// `false` if the file did not move, as when the user cancels.
    @discardableResult
    func convertToProject(suggesting name: String? = nil) -> Bool {
        guard hasOpenFile, project == nil else { return false }
        let tab = activeTab
        let old = tab.url
        guard confirmReplacingChanges(to: tab) else { return false }
        let panel = NSSavePanel()
        panel.title = String(localized: "Convert to Project")
        panel.nameFieldLabel = String(localized: "Project Name:")
        panel.nameFieldStringValue =
            name ?? old?.deletingPathExtension().lastPathComponent ?? String(localized: "Untitled Project")
        panel.directoryURL = old?.deletingLastPathComponent()
        panel.prompt = String(localized: "Convert")
        if let old {
            panel.message = String(localized: "“\(old.lastPathComponent)” will move into this folder.")
        }
        guard panel.runModal() == .OK, let folder = panel.url else { return false }
        do {
            // Never into, or over, something already there.
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        } catch {
            Self.report(error)
            return false
        }
        openFolder(folder)
        let destination = folder.appending(path: old?.lastPathComponent ?? "main.scad")
        do {
            // The same file in a new place, so it keeps its conversations.
            try tab.rename(to: destination)
        } catch {
            Self.report(error)
        }
        guard let now = tab.url, now != old else { return false }
        if let old { RecentFiles.shared.forget(path: old.path) }
        RecentFiles.shared.note(now)
        follow(tab, with: agent)
        rescanProject()
        // Paths to neighbors it left behind no longer lead anywhere.
        if old != nil, !SourceReferences.references(in: tab.editor.text).isEmpty {
            let alert = NSAlert()
            alert.messageText = String(localized: "Check this file's include and use paths")
            alert.informativeText = String(
                localized: "Move the files it reads into the project folder, so that it can reach them."
            )
            alert.runModal()
        }
        return true
    }

    static func chooseFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = String(localized: "Open Folder")
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Takes the folder as this window's project; open tabs stay.
    private func openFolder(_ url: URL) {
        if let other = Self.all.first(where: { $0.project?.isFolder(at: url) == true }) {
            other.window?.makeKeyAndOrderFront(nil)
            return
        }
        closeProject()
        let project = ProjectModel(root: url)
        self.project = project
        for tab in tabs {
            tab.projectRoot = project.root
        }
        RecentFiles.shared.note(url)
        follow(activeTab, with: agent)
        Task { await project.rescan() }
        Task { await project.git.refresh() }
    }

    func closeProject() {
        guard let project else { return }
        closedProjects.append(project)
        closeGitTab()
        self.project = nil
        for tab in tabs {
            tab.projectRoot = nil
        }
        follow(activeTab, with: agent)
    }

    /// Brings up what an entry of the project's outline stands for: opens its file,
    /// and goes to it if it is something inside one.
    func show(_ item: OutlineItem) {
        if let file = item.file {
            let url = URL(filePath: file)
            open(url)
            guard activeTab.isFile(at: url) else { return }
        }
        guard item.kind != .document else { return }
        let tab = activeTab
        showEditor()
        // A tab only now made has to reach the window before it can be scrolled.
        Task { tab.editor.jump(to: item) }
    }

    /// Opens the file a compiler report names, at its line.
    func show(_ problem: Problem) {
        guard let file = problem.file, let directory = activeTab.directory else { return }
        let url = URL(filePath: file, relativeTo: directory).standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        open(url)
        let tab = activeTab
        guard tab.isFile(at: url), let line = problem.line else { return }
        showEditor()
        Task { tab.editor.jump(toLine: line) }
    }

    /// A file was written: what reads it is out of date.
    func filesChanged(except written: DocumentTab? = nil) {
        for tab in tabs where tab !== written && tab.readsOtherFiles {
            if tab.id == activeID { tab.rebuild() } else { tab.isStale = true }
        }
    }

    func rescanProject() {
        guard let project else { return }
        Task { await project.git.refresh() }
        Task {
            // Written by something else while the window was away.
            if await project.rescan() { filesChanged() }
        }
    }

    /// Catches up with what other applications wrote while the window was away.
    private func syncWithDisk() {
        var reloaded = false
        for tab in tabs where tab.reloadIfChanged() {
            reloaded = true
        }
        if reloaded { filesChanged() }
        rescanProject()
    }

    // MARK: Files

    private static var fileTypes: [UTType] {
        [UTType(filenameExtension: "scad") ?? .plainText]
    }

    /// What the user picks in the Open panel, files or a project folder; nothing if
    /// they cancel.
    static func chooseFiles() -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowedContentTypes = fileTypes + [.plainText]
        panel.allowsMultipleSelection = true
        return panel.runModal() == .OK ? panel.urls : []
    }

    /// Shows the file, in the tab or window that already has it if one does.
    func open(_ url: URL) {
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue {
            openFolder(url)
            return
        }
        for workspace in [self] + Self.all.filter({ $0 !== self }) {
            if let tab = workspace.tabs.first(where: { $0.isFile(at: url) }) {
                workspace.select(tab)
                workspace.window?.makeKeyAndOrderFront(nil)
                RecentFiles.shared.note(url)
                return
            }
        }
        do {
            let tab = try DocumentTab(contentsOf: url)
            // An untouched tab the assistant is working or talking about stays.
            let isSpare =
                activeTab.isDisposable && !agent.isWorking(on: activeTab)
                && agent.thread?.summary.fileID != activeTab.fileID
            let replaced = isSpare ? activeTab : nil
            add(tab)
            if let replaced { tabs.removeAll { $0.id == replaced.id } }
            RecentFiles.shared.note(url)
        } catch {
            Self.report(error)
        }
    }

    func open(recent entry: RecentFiles.Entry) {
        guard let url = RecentFiles.shared.resolve(entry) else {
            RecentFiles.shared.forget(path: entry.path)
            Self.report(CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: entry.path]))
            return
        }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        open(url)
    }

    /// `false` if nothing was written.
    @discardableResult
    func save(_ tab: DocumentTab) -> Bool {
        guard hasOpenFile else { return false }
        guard let url = tab.url else { return saveAs(tab) }
        guard confirmReplacingChanges(to: tab) else { return false }
        return write(tab, to: url)
    }

    /// `true` unless something else has written the file and the user minds.
    private func confirmReplacingChanges(to tab: DocumentTab) -> Bool {
        guard tab.changedOnDisk else { return true }
        let alert = NSAlert()
        alert.messageText = String(localized: "“\(tab.name)” was changed by another application.")
        alert.informativeText = String(localized: "Saving replaces those changes with what is here.")
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.addButton(withTitle: String(localized: "Save Anyway"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    @discardableResult
    func saveAs(_ tab: DocumentTab) -> Bool {
        guard hasOpenFile, let url = chooseDestination(for: tab, to: NSSavePanel()) else { return false }
        return write(tab, to: url)
    }

    /// A double click on a tab: a first save, or else a new name for the file.
    func saveOrRename(_ tab: DocumentTab) {
        guard hasOpenFile else { return }
        select(tab)
        guard let old = tab.url else {
            saveAs(tab)
            return
        }
        // With the folder to hand the name is typed on the tab. The sandbox grants a
        // file opened on its own and nothing beside it, so that one needs the panel.
        if OpenSCADProcess.canRead(old.deletingLastPathComponent()) {
            renaming = Renaming(url: old, place: .tab(tab.id))
            return
        }
        let panel = NSSavePanel()
        panel.title = String(localized: "Rename")
        panel.prompt = String(localized: "Rename")
        guard confirmReplacingChanges(to: tab),
            let url = chooseDestination(for: tab, to: panel)
        else { return }
        let move = ProjectReferences.Move(from: FileIdentity.path(of: old), to: FileIdentity.path(of: url))
        guard let updates = project == nil ? false : askToUpdateReferences(for: move) else { return }
        do {
            try tab.rename(to: url)
        } catch {
            Self.report(error)
        }
        // It may have failed only to remove the old file, with the new one written.
        guard let now = tab.url, now.path != old.path else { return }
        RecentFiles.shared.forget(path: old.path)
        RecentFiles.shared.note(now)
        if updates { updateReferences(for: move) }
        follow(tab, with: agent)
        filesChanged(except: tab)
        rescanProject()
    }

    private func chooseDestination(for tab: DocumentTab, to panel: NSSavePanel) -> URL? {
        panel.allowedContentTypes = Self.fileTypes
        panel.nameFieldStringValue = tab.url?.lastPathComponent ?? "\(tab.name).scad"
        panel.directoryURL = tab.directory
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        // Two tabs on one file would overwrite each other.
        if let other = Self.all.flatMap(\.tabs).first(where: { $0.id != tab.id && $0.isFile(at: url) }) {
            let alert = NSAlert()
            alert.messageText = String(localized: "“\(other.name)” is open in another tab.")
            alert.informativeText = String(localized: "Close it first, or save under another name.")
            alert.runModal()
            return nil
        }
        return url
    }

    private func write(_ tab: DocumentTab, to url: URL) -> Bool {
        do {
            try tab.save(to: url)
        } catch {
            Self.report(error)
            return false
        }
        RecentFiles.shared.note(url)
        // Saving may have given the file another identity.
        if tab.id == activeID { follow(tab, with: agent) }
        filesChanged(except: tab)
        rescanProject()
        return true
    }

    static func report(_ error: any Error) {
        NSAlert(error: error).runModal()
    }

    // MARK: Closing

    /// Offers to save what would be lost. `false` if the user cancels.
    private func confirmClosing(_ tab: DocumentTab) -> Bool {
        guard tab.isEdited else { return true }
        select(tab)
        let alert = NSAlert()
        alert.messageText = String(localized: "Do you want to save the changes to “\(tab.name)”?")
        alert.informativeText = String(localized: "Your changes will be lost if you don't save them.")
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.addButton(withTitle: String(localized: "Don't Save")).hasDestructiveAction = true
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save(tab)
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    func confirmClosingAll() -> Bool {
        tabs.allSatisfy { confirmClosing($0) }
    }

    // MARK: Window

    func attach(_ window: NSWindow) {
        self.window = window
        if !Self.all.contains(where: { $0 === self }) { Self.all.append(self) }
        // Not while SwiftUI is still putting the window together.
        Task {
            let waiting = Self.pending
            Self.pending = []
            for action in waiting {
                action(self)
            }
        }
    }

    func becameFrontmost() {
        syncWithDisk()
        guard Self.all.last !== self else { return }
        Self.all.removeAll { $0 === self }
        Self.all.append(self)
    }

    func windowClosed() {
        agent.stop()
        project?.release()
        for closed in closedProjects {
            closed.release()
        }
        Self.all.removeAll { $0 === self }
    }

    private static func profilingText() -> String? {
        #if DEBUG
            // Lets a large file be loaded for profiling: SCADIFIER_OPEN=generate:5000
            if let request = ProcessInfo.processInfo.environment["SCADIFIER_OPEN"],
                request.hasPrefix("generate:"), let count = Int(request.dropFirst(9))
            {
                return (0..<count / 10).map { index in
                    """
                    // Part \(index)
                    module part_\(index)(size = 10, label = "p\(index)") {
                        difference() {
                            cube([size, size, size / 2], center = true);
                            translate([0, 0, 1])
                                cylinder(h = size, r = size / 4, $fn = 32);
                        }
                    }
                    part_\(index)(size = \(index % 20 + 5));


                    """
                }.joined()
            }
        #endif
        return nil
    }
}
