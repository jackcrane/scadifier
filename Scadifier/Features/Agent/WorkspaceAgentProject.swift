import Foundation

/// A window's file as the assistant works on it, with the project folder around it
/// when the file is part of one.
final class WorkspaceAgentProject: AgentProject, AgentFolder {
    /// The window owns the assistant, which holds this.
    private weak var workspace: Workspace?
    let tab: DocumentTab

    init(workspace: Workspace, tab: DocumentTab) {
        self.workspace = workspace
        self.tab = tab
    }

    // MARK: The file

    var projectText: String { tab.editor.projectText }
    var projectRevision: Int { tab.editor.projectRevision }
    var projectSelection: (lines: ClosedRange<Int>, text: String)? { tab.editor.projectSelection }
    var projectDirectory: URL? { tab.editor.projectDirectory }
    var projectRoot: URL? { tab.editor.projectRoot }

    func replaceProject(with text: String) {
        tab.editor.replaceProject(with: text)
    }

    var folder: (any AgentFolder)? {
        workspace?.isInProject(tab.url) == true ? self : nil
    }

    func convertToProject(suggesting name: String?) -> Bool {
        guard let workspace, workspace.openTabs.contains(where: { $0 === tab }) else { return false }
        workspace.select(tab)
        return workspace.convertToProject(suggesting: name)
    }

    // MARK: The folder

    var name: String { workspace?.project?.name ?? "" }
    var root: URL { URL(filePath: rootPath, directoryHint: .isDirectory) }
    private var rootPath: String { workspace?.project.map { FileIdentity.path(of: $0.root) } ?? "/" }

    var activePath: String { tab.url.map { relative(FileIdentity.path(of: $0)) } ?? ProjectText.path }

    private static let maximumFiles = 500
    private static let types: Set<String> = [
        "scad", "stl", "off", "3mf", "amf", "svg", "dxf", "png", "dat", "csv", "json",
    ]

    fileprivate func relative(_ path: String) -> String {
        path.hasPrefix(rootPath + "/") ? String(path.dropFirst(rootPath.count + 1)) : path
    }

    private func url(_ path: String) -> URL {
        root.appending(path: path)
    }

    /// Where `path` really is, refusing what leads out of the project.
    private func checked(_ path: String) throws -> URL {
        if let problem = ProjectCheck.problem(withPath: path) { throw ProjectText.Failure(message: problem) }
        let url = url(path)
        // A link inside the folder may point anywhere.
        var existing = url
        while !FileManager.default.fileExists(atPath: existing.path), existing.path != "/" {
            existing.deleteLastPathComponent()
        }
        guard ProjectReferences.covers(rootPath, FileIdentity.path(of: existing)) else {
            throw ProjectText.Failure(message: "\(path) leads outside the project.")
        }
        return url
    }

    func files() -> [AgentFile] {
        guard
            let found = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            )
        else { return [] }
        var files: [AgentFile] = []
        for case let url as URL in found where Self.types.contains(url.pathExtension.lowercased()) {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else { continue }
            files.append(AgentFile(path: relative(FileIdentity.path(of: url)), bytes: values?.fileSize ?? 0))
            if files.count >= Self.maximumFiles { break }
        }
        return files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private func openTab(_ path: String) -> DocumentTab? {
        workspace?.tabsShowing(FileIdentity.path(of: url(path))).first { $0.tab.isFile(at: url(path)) }?.tab
    }

    func text(of path: String) -> String? {
        guard let url = try? checked(path) else { return nil }
        if let open = openTab(path) { return open.editor.projectText }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            size <= ProjectText.maximumBytes
        else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    func hasUnsavedChanges(_ path: String) -> Bool {
        openTab(path)?.isEdited ?? false
    }

    func write(_ text: String?, to path: String) throws {
        let url = try checked(path)
        guard let workspace else { return }
        // Found before it goes, as a path to nothing no longer resolves.
        let showing = workspace.tabsShowing(FileIdentity.path(of: url))
        let open = openTab(path)
        if let open, open.isEdited, open.changedOnDisk {
            throw ProjectText.Failure(
                message: "\(path) has unsaved changes and was also changed by another application. "
                    + "Ask the user to settle that first."
            )
        }
        guard let text else {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            for (owner, tab) in showing {
                owner.discard(tab)
            }
            workspace.refreshAfterFileOperation()
            return
        }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(text.utf8).write(to: url, options: .atomic)
        if let open {
            // One undo step, so the user can take it back where they see it.
            if open === tab { open.editor.replaceProject(with: text) } else { open.editor.reload(text) }
            open.take(written: text, buffer: nil)
        }
        workspace.filesChanged(except: open)
        workspace.rescanProject()
    }

    func move(_ path: String, to destination: String) throws {
        let from = try checked(path)
        let to = try checked(destination)
        guard let workspace else { return }
        let isRecasing = path.lowercased() == destination.lowercased()
        guard isRecasing || !FileManager.default.fileExists(atPath: to.path) else {
            throw ProjectText.Failure(message: "\(destination) already exists.")
        }
        let source = FileIdentity.path(of: from)
        try FileManager.default.createDirectory(
            at: to.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let move = ProjectReferences.Move(from: source, to: rootPath + "/" + destination)
        // Their paths are read while the file is still there to resolve.
        let open = workspace.tabsShowing(source).map(\.tab)
        guard Darwin.rename(from.path, to.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        FileIdentity().move(from: move.from, to: move.to)
        for tab in open {
            tab.relocate(to: URL(filePath: move.to))
        }
        RecentFiles.shared.forget(path: from.path)
        workspace.updateReferences(for: move)
        workspace.refreshAfterFileOperation()
    }

    func show(_ path: String) {
        guard let url = try? checked(path), FileManager.default.fileExists(atPath: url.path) else { return }
        workspace?.open(url)
    }
}

// MARK: The repository

extension WorkspaceAgentProject: AgentGit {
    var git: (any AgentGit)? {
        folder != nil && workspace?.project != nil ? self : nil
    }

    var model: GitModel {
        // `git` is offered only with a project open.
        workspace?.git ?? GitModel(root: root)
    }

    var unsavedFiles: [String] {
        (workspace?.unsavedProjectTabs ?? []).compactMap { tab in
            tab.url.map { relative(FileIdentity.path(of: $0)) }
        }
    }

    func filesWritten() {
        // The file the assistant is on stays open, whatever became of it.
        workspace?.syncAfterGit(keeping: tab)
    }

    func confirm(_ title: String, _ detail: String, button: String) -> Bool {
        Workspace.confirm(title, detail, button: button)
    }
}
