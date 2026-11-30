import AppKit

/// What can be done to the files of a project, keeping the files that read them in mind.
extension Workspace {
    private typealias Source = (path: String, text: String)

    // MARK: Making

    func newFile(in folder: URL) {
        guard
            var name = Self.askName(
                String(localized: "New File"),
                button: String(localized: "Create"),
                "part.scad"
            )
        else { return }
        if (name as NSString).pathExtension.lowercased() != "scad" { name += ".scad" }
        let url = folder.appending(path: name)
        do {
            try Data().write(to: url, options: .withoutOverwriting)
        } catch {
            Self.report(error)
            return
        }
        rescanProject()
        open(url)
    }

    func newFolder(in folder: URL) {
        guard
            let name = Self.askName(
                String(localized: "New Folder"),
                button: String(localized: "Create"),
                "parts"
            )
        else { return }
        do {
            try FileManager.default.createDirectory(
                at: folder.appending(path: name),
                withIntermediateDirectories: false
            )
        } catch {
            Self.report(error)
        }
        rescanProject()
    }

    /// A copy beside the original, as it is on disk.
    func duplicate(_ url: URL) {
        let folder = url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent
        let suffix = url.pathExtension.isEmpty ? "" : ".\(url.pathExtension)"
        let copy = (1...).lazy
            .map { folder.appending(path: "\(base) copy\($0 > 1 ? " \($0)" : "")\(suffix)") }
            .first { !FileManager.default.fileExists(atPath: $0.path) }!
        do {
            try FileManager.default.copyItem(at: url, to: copy)
        } catch {
            Self.report(error)
        }
        rescanProject()
    }

    // MARK: Removing

    /// Moves a file or folder to the Trash, first saying what would miss it.
    func trash(_ url: URL) {
        let path = FileIdentity.path(of: url)
        let dependents = ProjectReferences.dependents(on: path, in: sources())
        let edited = tabsShowing(path).filter { $0.tab.isEdited }
        if !dependents.isEmpty || !edited.isEmpty {
            let alert = NSAlert()
            alert.alertStyle = .warning
            var warnings: [String] = []
            if dependents.isEmpty {
                alert.messageText = String(localized: "Move “\(url.lastPathComponent)” to the Trash?")
            } else {
                alert.messageText = String(localized: "Other files depend on “\(url.lastPathComponent)”")
                warnings.append(String(localized: "These include or use it:"))
                warnings.append(list(dependents))
                warnings.append("")
                warnings.append(
                    url.hasDirectoryPath
                        ? String(localized: "Deleting this folder may cause errors in the project.")
                        : String(localized: "Deleting this file may cause errors in the project.")
                )
            }
            if !edited.isEmpty {
                warnings.append(String(localized: "Unsaved changes in its open tabs will be lost."))
            }
            alert.informativeText = warnings.joined(separator: "\n")
            // First, so that Return does the safe thing.
            alert.addButton(withTitle: String(localized: "Cancel"))
            alert.addButton(withTitle: String(localized: "Continue")).hasDestructiveAction = true
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        // Found before it goes, as a path to nothing no longer resolves.
        let open = tabsShowing(path)
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        } catch {
            Self.report(error)
            return
        }
        for (workspace, tab) in open {
            workspace.discard(tab)
        }
        RecentFiles.shared.forget(path: url.path)
        refreshAfterFileOperation()
    }

    // MARK: Renaming

    /// Takes, or drops, the name typed in place.
    func finishRename(taking: Bool) {
        guard let renaming else { return }
        self.renaming = nil
        guard taking else { return }
        let name = renaming.name(for: renaming.text)
        // Not while the field is still giving up the keyboard: this may ask a question.
        Task { rename(renaming.url, to: name) }
    }

    private func rename(_ url: URL, to name: String) {
        let old = url.lastPathComponent
        guard name != old else { return }
        // It may have appeared since the name was typed.
        if let reason = Renaming(url: url, place: .outline).problem(with: name) {
            let alert = NSAlert()
            alert.messageText = reason
            alert.runModal()
            return
        }
        let destination = url.deletingLastPathComponent().appending(path: name)
        let from = FileIdentity.path(of: url)
        let move = ProjectReferences.Move(
            from: from,
            to: ((from as NSString).deletingLastPathComponent as NSString).appendingPathComponent(name)
        )
        guard let update = askToUpdateReferences(for: move) else { return }
        // Their paths are read while the files are still there to resolve.
        let open = tabsShowing(from).compactMap { _, tab in
            tab.url.map { (tab: tab, path: FileIdentity.path(of: $0)) }
        }
        // Of the system's calls, the one that will change capitals alone.
        guard Darwin.rename(url.path, destination.path) == 0 else {
            Self.report(POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO))
            return
        }
        FileIdentity().move(from: move.from, to: move.to)
        for (tab, path) in open {
            tab.relocate(to: URL(filePath: move.apply(to: path)))
        }
        RecentFiles.shared.forget(path: url.path)
        if update { updateReferences(for: move) }
        refreshAfterFileOperation()
    }

    /// Whether to rewrite what refers to something about to move; `nil` to not move
    /// it after all. Nothing to rewrite is not asked about.
    func askToUpdateReferences(for move: ProjectReferences.Move) -> Bool? {
        let exists = { FileManager.default.fileExists(atPath: $0) }
        var affected: [String] = []
        for source in sources() where !affected.contains(source.path) {
            if ProjectReferences.updating(source.text, at: source.path, for: move, exists: exists) != nil {
                affected.append(source.path)
            }
        }
        guard !affected.isEmpty else { return false }
        let alert = NSAlert()
        alert.messageText = String(
            localized: "Update references to “\((move.from as NSString).lastPathComponent)”?"
        )
        alert.informativeText = [
            String(localized: "These files have include or use paths that the rename would break:"),
            list(affected),
        ].joined(separator: "\n")
        alert.addButton(withTitle: String(localized: "Update References"))
        alert.addButton(withTitle: String(localized: "Don't Update"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return true
        case .alertSecondButtonReturn: return false
        default: return nil
        }
    }

    /// Rewrites references once `move` has happened, both on disk and in open tabs.
    /// A tab's unsaved changes stay unsaved.
    func updateReferences(for move: ProjectReferences.Move) {
        let back = ProjectReferences.Move(from: move.to, to: move.from)
        let existed = { (path: String) in
            FileManager.default.fileExists(
                atPath: ProjectReferences.covers(move.from, path) ? move.apply(to: path) : path
            )
        }
        for path in projectFiles() {
            let before = back.apply(to: path)
            var written: String?
            if let text = try? String(contentsOfFile: path, encoding: .utf8),
                let updated = ProjectReferences.updating(text, at: before, for: move, exists: existed)
            {
                do {
                    try Data(updated.utf8).write(to: URL(filePath: path), options: .atomic)
                    written = updated
                } catch {
                    Self.report(error)
                    continue
                }
            }
            for (_, tab) in tabsShowing(path) {
                let buffer = ProjectReferences.updating(
                    tab.editor.text,
                    at: before,
                    for: move,
                    exists: existed
                )
                tab.take(written: written, buffer: buffer)
            }
        }
    }

    // MARK: Looking

    /// The project's `.scad` files, read fresh.
    private func projectFiles() -> [String] {
        guard let root = project?.root,
            let found = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            )
        else { return [] }
        var files: [String] = []
        for case let url as URL in found where url.pathExtension.lowercased() == "scad" {
            files.append(FileIdentity.path(of: url))
            if files.count >= ProjectScan.maximumFiles { break }
        }
        return files.sorted()
    }

    /// Each file as saved and, where a tab has changes, as it is being typed.
    private func sources() -> [Source] {
        projectFiles().flatMap { path -> [Source] in
            let saved =
                (try? String(contentsOfFile: path, encoding: .utf8)).map { [(path: path, text: $0)] } ?? []
            return saved
                + tabsShowing(path).filter { $0.tab.isEdited }.map { (path: path, text: $0.tab.editor.text) }
        }
    }

    /// The tabs, in any window, of files at or inside `path`.
    private func tabsShowing(_ path: String) -> [(workspace: Workspace, tab: DocumentTab)] {
        ([self] + Self.all.filter { $0 !== self }).flatMap { workspace in
            workspace.openTabs
                .filter { tab in
                    tab.url.map { ProjectReferences.covers(path, FileIdentity.path(of: $0)) } ?? false
                }
                .map { (workspace, $0) }
        }
    }

    /// Names as the project's own paths, a line each.
    private func list(_ paths: [String]) -> String {
        let root = project.map { FileIdentity.path(of: $0.root) + "/" } ?? ""
        let shown = 12
        var lines = paths.prefix(shown).map { "• " + $0.replacingOccurrences(of: root, with: "") }
        if paths.count > shown { lines.append(String(localized: "• and \(paths.count - shown) more")) }
        return lines.joined(separator: "\n")
    }

    private func refreshAfterFileOperation() {
        for workspace in Self.all {
            workspace.filesChanged()
            workspace.rescanProject()
        }
    }

    private static func askName(_ title: String, button: String, _ suggestion: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: String(localized: "Cancel"))
        let field = NSTextField(string: suggestion)
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        // The extension is there to be kept, so only what comes before it is selected.
        DispatchQueue.main.async {
            field.currentEditor()?.selectedRange = NSRange(
                location: 0,
                length: ((suggestion as NSString).deletingPathExtension as NSString).length
            )
        }
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains(":") else {
            NSSound.beep()
            return nil
        }
        return name
    }
}
