import AppKit

/// What a window does with its project's repository: asking what it needs to know,
/// and keeping the open files in step with what git writes.
extension Workspace {
    var git: GitModel? { project?.git }

    /// Files are not to change under an assistant at work.
    var canChangeFilesWithGit: Bool { git?.isBusy == false && !agent.isRunning }

    // MARK: Keeping in step

    /// Open files of the project with changes that git would not see.
    var unsavedProjectTabs: [DocumentTab] {
        guard let root = project?.root else { return [] }
        return tabsShowing(FileIdentity.path(of: root)).map(\.tab).filter(\.isEdited)
    }

    /// Offers to save them. `false` if the user would not.
    private func saveBeforeGit() -> Bool {
        let edited = unsavedProjectTabs
        guard !edited.isEmpty else { return true }
        let alert = NSAlert()
        alert.messageText = String(localized: "Save your changes first?")
        alert.informativeText =
            String(localized: "Git works with what is on disk. These files have unsaved changes:")
            + "\n" + edited.map { "• " + $0.name }.joined(separator: "\n")
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        return edited.allSatisfy { save($0) }
    }

    /// Catches up with files git wrote, added or removed. Tabs of removed files
    /// close, apart from `kept`.
    func syncAfterGit(keeping kept: DocumentTab? = nil) {
        guard let root = project?.root else { return }
        for (workspace, tab) in tabsShowing(FileIdentity.path(of: root)) {
            guard let url = tab.url else { continue }
            if FileManager.default.fileExists(atPath: url.path) {
                _ = tab.reloadIfChanged()
            } else if !tab.isEdited, tab !== kept {
                workspace.discard(tab)
            }
        }
        refreshAfterFileOperation()
    }

    /// Does what the user asked of git, reporting what goes wrong and asking for
    /// what is missing.
    private func withGit<T: Sendable>(
        changingFiles: Bool = false,
        _ operation: @escaping @Sendable (GitRepository) async throws -> T,
        then done: @escaping (T) -> Void = { (_: T) in }
    ) {
        guard let git else { return }
        if changingFiles {
            guard !agent.isRunning else {
                Self.tell(String(localized: "Wait for the assistant to finish, or stop it first."))
                return
            }
            guard saveBeforeGit() else { return }
        }
        Task {
            do {
                let value = try await git.perform(operation)
                if changingFiles { syncAfterGit() }
                done(value)
            } catch GitFailure.needsIdentity {
                if askIdentity() { withGit(changingFiles: changingFiles, operation, then: done) }
            } catch GitFailure.needsCredential(let server) {
                if askCredential(for: server) { withGit(changingFiles: changingFiles, operation, then: done) }
            } catch {
                // It may have got part of the way.
                if changingFiles { syncAfterGit() }
                Self.tell(String(localized: "Git couldn't do that."), error.localizedDescription)
            }
        }
    }

    // MARK: Asking

    private static func tell(_ title: String, _ detail: String = "") {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.runModal()
    }

    static func confirm(_ title: String, _ detail: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        // First, so that Return does the safe thing.
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.addButton(withTitle: button).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }

    /// A form of one field per entry; `nil` if cancelled or one is left empty.
    private static func ask(
        _ title: String,
        _ detail: String = "",
        button: String,
        fields: [(placeholder: String, value: String, isSecret: Bool)]
    ) -> [String]? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: String(localized: "Cancel"))
        let inputs = fields.map { field in
            let input = field.isSecret ? NSSecureTextField() : NSTextField()
            input.placeholderString = field.placeholder
            input.stringValue = field.value
            input.widthAnchor.constraint(equalToConstant: 280).isActive = true
            return input
        }
        let stack = NSStackView(views: inputs)
        stack.orientation = .vertical
        stack.spacing = 8
        stack.frame = NSRect(x: 0, y: 0, width: 280, height: CGFloat(inputs.count) * 32 - 8)
        alert.accessoryView = stack
        alert.window.initialFirstResponder = inputs.first
        for (input, next) in zip(inputs, inputs.dropFirst()) {
            input.nextKeyView = next
        }
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let values = inputs.map { $0.stringValue.trimmingCharacters(in: .whitespaces) }
        guard values.allSatisfy({ !$0.isEmpty }) else {
            NSSound.beep()
            return nil
        }
        return values
    }

    func askIdentity() -> Bool {
        let current = GitSettings().identity
        guard
            let values = Self.ask(
                String(localized: "Who is committing?"),
                String(
                    localized: "Git records a name and email with each commit. Settings ▸ Git changes them."
                ),
                button: String(localized: "Continue"),
                fields: [
                    (String(localized: "Name"), current?.name ?? NSFullUserName(), false),
                    (String(localized: "Email"), current?.email ?? "", false),
                ]
            )
        else { return false }
        GitSettings().identity = .init(name: values[0], email: values[1])
        return true
    }

    func askCredential(for server: String) -> Bool {
        guard
            let values = Self.ask(
                String(localized: "Log in to \(server)"),
                String(
                    localized:
                        "Use an access token as the password. On GitHub, make one in Settings ▸ Developer settings."
                ),
                button: String(localized: "Log In"),
                fields: [
                    (
                        String(localized: "Username"), GitSettings().credential(for: server)?.username ?? "",
                        false
                    ),
                    (String(localized: "Access token"), "", true),
                ]
            )
        else { return false }
        GitSettings().set(.init(username: values[0], token: values[1]), for: server)
        return true
    }

    // MARK: Commands

    func gitInitialize() {
        withGit {
            try await $0.initialize()
        } then: { [weak self] in
            self?.refreshAfterFileOperation()
        }
    }

    /// Commits the changes chosen in the panel, with its message.
    func gitCommit() {
        guard let git, let snapshot = git.snapshot, !snapshot.changes.isEmpty || snapshot.operation != nil
        else { return }
        var message = git.message.trimmingCharacters(in: .whitespacesAndNewlines)
        if message.isEmpty {
            let suggestion: String =
                if case .merge(let source) = snapshot.operation {
                    "Merge \(source)"
                } else if snapshot.commits.isEmpty {
                    "Initial commit"
                } else {
                    ""
                }
            guard
                let values = Self.ask(
                    String(localized: "Commit"),
                    button: String(localized: "Commit"),
                    fields: [(String(localized: "Message"), suggestion, false)]
                )
            else { return }
            message = values[0]
        }
        guard saveBeforeGit() else { return }
        let excluded = git.excluded
        let text = message
        withGit { repository in
            var paths: [String]?
            if !excluded.isEmpty {
                // Read again: saving may have changed what there is.
                paths = try await repository.snapshot().changes
                    .filter { !excluded.contains($0.path) }
                    .flatMap { [$0.path] + ($0.original.map { [$0] } ?? []) }
            }
            try await repository.commit(text, paths: paths)
        } then: {
            git.message = ""
        }
    }

    func gitDiscard(_ change: GitSnapshot.Change) {
        guard
            Self.confirm(
                String(localized: "Discard changes to “\(change.path)”?"),
                change.kind == .untracked || change.kind == .added
                    ? String(localized: "The file will move to the Trash.")
                    : String(localized: "It goes back to how it was last committed. This can't be undone."),
                button: String(localized: "Discard")
            )
        else { return }
        // What is typed goes too, so there is nothing to save first.
        if let root = project?.root {
            for (_, tab) in tabsShowing(FileIdentity.path(of: root.appending(path: change.path))) {
                tab.revertEdits()
            }
        }
        withGit(changingFiles: true) { repository in
            try await repository.restore(change.path)
            if let original = change.original { try await repository.restore(original) }
        }
    }

    func gitNewBranch(from start: String? = nil) {
        guard
            let values = Self.ask(
                String(localized: "New Branch"),
                start.map { String(localized: "Starting at \($0).") } ?? "",
                button: String(localized: "Create"),
                fields: [(String(localized: "Branch name"), "", false)]
            )
        else { return }
        let name = values[0]
        withGit(changingFiles: true) { try await $0.createBranch(name, from: start) }
    }

    func gitSwitch(to branch: GitSnapshot.Branch) {
        withGit(changingFiles: true) { try await $0.switchBranch(branch) }
    }

    func gitRenameBranch(_ name: String) {
        guard
            let values = Self.ask(
                String(localized: "Rename Branch"),
                button: String(localized: "Rename"),
                fields: [(String(localized: "Branch name"), name, false)]
            )
        else { return }
        let new = values[0]
        withGit { try await $0.renameBranch(name, to: new) }
    }

    func gitDeleteBranch(_ name: String) {
        guard let git,
            Self.confirm(
                String(localized: "Delete the branch “\(name)”?"),
                "",
                button: String(localized: "Delete")
            )
        else { return }
        Task {
            do {
                try await git.perform { try await $0.deleteBranch(name) }
            } catch {
                guard error.localizedDescription.contains("not fully merged") else {
                    Self.tell(String(localized: "Git couldn't do that."), error.localizedDescription)
                    return
                }
                guard
                    Self.confirm(
                        String(localized: "“\(name)” has commits that aren't merged"),
                        String(localized: "Deleting it may lose them."),
                        button: String(localized: "Delete Anyway")
                    )
                else { return }
                withGit { try await $0.deleteBranch(name, force: true) }
            }
        }
    }

    func gitMerge(_ branch: String) {
        withGit(changingFiles: true) {
            try await $0.merge(branch)
        } then: { [weak self] result in
            self?.report(result)
        }
    }

    private func report(_ result: GitRepository.MergeResult) {
        switch result {
        case .upToDate: Self.tell(String(localized: "Already up to date."))
        case .merged: break
        case .conflicts(let paths):
            Self.tell(
                String(localized: "The merge has conflicts"),
                String(localized: "Settle each in the Git panel, or ask the assistant to, then commit.")
                    + "\n" + paths.map { "• " + $0 }.joined(separator: "\n")
            )
        }
    }

    func gitAbortMerge() {
        guard
            Self.confirm(
                String(localized: "Abort the merge?"),
                String(localized: "Settled conflicts and unsaved changes in this project are lost."),
                button: String(localized: "Abort Merge")
            )
        else { return }
        for tab in unsavedProjectTabs {
            tab.revertEdits()
        }
        withGit(changingFiles: true) { try await $0.abortMerge() }
    }

    func gitResolve(_ path: String, _ resolution: GitRepository.Resolution) {
        withGit(changingFiles: true) { try await $0.resolve(path, resolution) }
    }

    func gitRevert(_ commit: GitSnapshot.Commit) {
        guard
            Self.confirm(
                String(localized: "Revert “\(commit.subject)”?"),
                String(localized: "A new commit is made that undoes it."),
                button: String(localized: "Revert")
            )
        else { return }
        withGit(changingFiles: true) { try await $0.revert(commit.hash) }
    }

    func gitFetch() {
        withGit { try await $0.fetch() }
    }

    func gitPull() {
        withGit(changingFiles: true) {
            try await $0.pull()
        } then: { [weak self] result in
            self?.report(result)
        }
    }

    func gitPush() {
        withGit { try await $0.push() }
    }

    func gitAddRemote() {
        let isFirst = git?.snapshot?.remotes.isEmpty != false
        guard
            let values = Self.ask(
                String(localized: "Add Remote"),
                String(localized: "The https address of a repository, for example on GitHub."),
                button: String(localized: "Add"),
                fields: [
                    (String(localized: "Name"), isFirst ? "origin" : "", false),
                    ("https://github.com/you/project.git", "", false),
                ]
            )
        else { return }
        let (name, url) = (values[0], values[1])
        withGit { try await $0.addRemote(name, url: url) }
    }

    func gitEditRemote(_ remote: GitSnapshot.Remote) {
        guard
            let values = Self.ask(
                String(localized: "Address of “\(remote.name)”"),
                button: String(localized: "Save"),
                fields: [(String(localized: "Address"), remote.url, false)]
            )
        else { return }
        let url = values[0]
        withGit { try await $0.setRemote(remote.name, url: url) }
    }

    func gitRemoveRemote(_ remote: GitSnapshot.Remote) {
        guard
            Self.confirm(
                String(localized: "Remove the remote “\(remote.name)”?"),
                String(localized: "Nothing on the server changes."),
                button: String(localized: "Remove")
            )
        else { return }
        withGit { try await $0.removeRemote(remote.name) }
    }
}
