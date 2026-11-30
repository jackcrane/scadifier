import Foundation

/// The repository in one folder, and what the app does with it. Only a folder with
/// a `.git` of its own counts.
nonisolated struct GitRepository: Sendable {
    enum MergeResult: Sendable, Equatable {
        case upToDate
        case merged
        case conflicts([String])
    }

    enum Resolution: String, Sendable {
        /// Take the current branch's side.
        case ours
        /// Take the side being merged in.
        case theirs
        /// The file has been edited into shape.
        case resolved
        case delete
    }

    /// What a repository starts on. It stays by that name, and stays.
    static let defaultBranch = "main"
    static let remoteName = "remote"
    private static let commitLimit = 100
    private static let graphLimit = 500

    let root: URL
    // The rest are here for tests to stand in for.
    var installation = GitInstallation.current
    /// Added to what git is run with.
    var environment: [String: String] = [:]
    var settings = GitSettings()
    var trash: @Sendable (URL) throws -> Void = {
        try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
    }

    var exists: Bool {
        FileManager.default.fileExists(atPath: root.appending(path: ".git").path)
    }

    // MARK: Running

    /// Settings that hold whatever the user's and the repository's say. Hooks are
    /// not run: a folder from someone else is not to run programs of its choosing.
    private var fixed: [String] {
        var settings = [
            "core.hooksPath=/dev/null", "core.fsmonitor=false", "core.quotePath=false",
            "init.defaultBranch=\(Self.defaultBranch)",
        ]
        // There is nothing to sign with where there is no git of the user's own.
        if installation?.isBundled == true {
            settings += ["commit.gpgSign=false", "tag.gpgSign=false"]
        }
        return settings
    }

    private func execute(
        _ arguments: [String],
        config: [String] = [],
        environment: [String: String] = [:],
        timeout: Duration = .seconds(60)
    ) async throws -> GitProcess.Outcome {
        let settings = (fixed + config).flatMap { ["-c", $0] }
        return try await GitProcess.run(
            installation,
            settings + ["--literal-pathspecs"] + arguments,
            in: root,
            environment: self.environment.merging(environment) { $1 },
            timeout: timeout
        )
    }

    /// Runs git, throwing what it said if it fails.
    @discardableResult
    private func git(_ arguments: [String], environment: [String: String] = [:]) async throws -> String {
        let outcome = try await execute(arguments, environment: environment)
        guard outcome.status == 0 else { throw GitFailure.message(outcome.message) }
        return outcome.output
    }

    private func succeeds(_ arguments: [String]) async -> Bool {
        (try? await execute(arguments))?.status == 0
    }

    /// Who to commit as. The user's own git says, by its configuration; only the
    /// bundled one, which may have none, takes what was entered in the app.
    private func identity() async throws -> [String: String] {
        let named = await succeeds(["config", "--get", "user.name"])
        let mailed = await succeeds(["config", "--get", "user.email"])
        if named, mailed { return [:] }
        guard installation?.isBundled == true, let identity = settings.identity else {
            throw GitFailure.needsIdentity
        }
        return [
            "GIT_AUTHOR_NAME": identity.name, "GIT_AUTHOR_EMAIL": identity.email,
            "GIT_COMMITTER_NAME": identity.name, "GIT_COMMITTER_EMAIL": identity.email,
        ]
    }

    /// A name given by someone, with dashes for its spaces, which git does not
    /// allow, and kept from being read as an option.
    private func checked(branch name: String) async throws -> String {
        let name = name.split(whereSeparator: \.isWhitespace).joined(separator: "-")
        guard !name.hasPrefix("-"), await succeeds(["check-ref-format", "--branch", name]) else {
            throw GitFailure.message(String(localized: "“\(name)” is not a valid branch name."))
        }
        return name
    }

    private func checked(argument: String) throws -> String {
        guard !argument.isEmpty, !argument.hasPrefix("-") else {
            throw GitFailure.message(String(localized: "“\(argument)” can't be used here."))
        }
        return argument
    }

    // MARK: Reading

    func snapshot() async throws -> GitSnapshot {
        var snapshot = GitSnapshot()
        snapshot.read(
            status: try await git(["status", "--porcelain=v2", "--branch", "-z", "--untracked-files=all"])
        )
        snapshot.branches = GitSnapshot.branches(
            from: try await git([
                "for-each-ref", "--format=\(GitSnapshot.branchFormat)", "refs/heads", "refs/remotes",
            ])
        )
        // Fails, rightly, before the first commit.
        snapshot.commits = (try? await log(limit: Self.commitLimit)) ?? []
        snapshot.graph = GitGraph((try? await graph()) ?? [])
        snapshot.remotes = GitSnapshot.remotes(from: try await git(["remote", "-v"]))
        snapshot.operation = operation()
        // A branch not yet on the remote has no count of its own.
        if snapshot.upstream == nil, !snapshot.remotes.isEmpty, !snapshot.commits.isEmpty {
            let count = try? await git(["rev-list", "--count", "HEAD", "--not", "--remotes", "--"])
            snapshot.ahead = count.flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0
        }
        return snapshot
    }

    private func operation() -> GitSnapshot.Operation? {
        let folder = root.appending(path: ".git")
        func has(_ name: String) -> Bool {
            FileManager.default.fileExists(atPath: folder.appending(path: name).path)
        }
        if has("MERGE_HEAD") {
            // "Merge branch 'lid'" and the like.
            let message =
                (try? String(contentsOf: folder.appending(path: "MERGE_MSG"), encoding: .utf8)) ?? ""
            let first = message.prefix { $0 != "\n" }
            // A pull merges a branch of the same name as the one it goes into.
            if first.contains("' of ") || first.contains("remote-tracking") {
                return .merge(source: Self.remoteName)
            }
            let quoted = first.split(separator: "'", omittingEmptySubsequences: false)
            return .merge(source: quoted.count > 2 ? String(quoted[1]) : String(first))
        }
        if has("rebase-merge") || has("rebase-apply") { return .other("rebase") }
        if has("CHERRY_PICK_HEAD") { return .other("cherry-pick") }
        if has("REVERT_HEAD") { return .other("revert") }
        return nil
    }

    func log(limit: Int, revision: String? = nil, path: String? = nil) async throws -> [GitSnapshot.Commit] {
        var arguments = ["log", "-n", "\(limit)", "--decorate=full", "--format=\(GitSnapshot.logFormat)"]
        if let revision { arguments.append(try checked(argument: revision)) }
        arguments.append("--")
        if let path { arguments.append(path) }
        return GitSnapshot.commits(from: try await git(arguments))
    }

    /// Every branch's and tag's commits, children before parents.
    private func graph() async throws -> [GitSnapshot.Commit] {
        GitSnapshot.commits(
            from: try await git([
                "log", "-n", "\(Self.graphLimit)", "--date-order", "--decorate=full",
                "--format=\(GitSnapshot.logFormat)", "--branches", "--remotes", "--tags", "HEAD", "--",
            ])
        )
    }

    /// For diffs read by the app, whatever the repository would have them look like.
    private static let patchOptions = [
        "--no-ext-diff", "--no-textconv", "--no-color", "-M", "--src-prefix=a/", "--dst-prefix=b/",
    ]

    /// What has changed in the files since the last commit.
    func patch(of changes: [GitSnapshot.Change]) async throws -> GitPatch {
        let hasCommits = await succeeds(["rev-parse", "--verify", "-q", "HEAD"])
        // Files git does not know yet are compared with nothing.
        let isNew = { (change: GitSnapshot.Change) in change.kind == .untracked || !hasCommits }
        var patch = GitPatch()
        let tracked = changes.filter { !isNew($0) }
        if !tracked.isEmpty {
            let paths = tracked.flatMap { [$0.path] + ($0.original.map { [$0] } ?? []) }
            let text = try await git(["diff"] + Self.patchOptions + ["HEAD", "--"] + paths)
            patch.files = GitPatch(text).files
        }
        for change in changes where isNew(change) {
            // Exits with one when there is a difference, which there always is.
            let outcome = try await execute(
                ["diff", "--no-index"] + Self.patchOptions + ["--", "/dev/null", change.path]
            )
            guard outcome.status <= 1 else { throw GitFailure.message(outcome.message) }
            var files = GitPatch(outcome.output).files
            // An empty file has no difference to print.
            if files.isEmpty { files = [GitPatch.File(path: change.path, isNew: true)] }
            patch.files += files
        }
        patch.files.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        return patch
    }

    /// What a commit changed, from its first parent if it has several.
    func patch(ofCommit revision: String) async throws -> GitPatch {
        let revision = try checked(argument: revision)
        return GitPatch(
            try await git(
                ["show", "-p", "--diff-merges=first-parent", "--format="] + Self.patchOptions + [
                    revision, "--",
                ]
            )
        )
    }

    /// A commit's whole message.
    func message(of revision: String) async throws -> String {
        try await git(["show", "-s", "--format=%B", try checked(argument: revision), "--"])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Changes not yet committed, or between two revisions, or from one to now.
    func diff(from: String? = nil, to: String? = nil, path: String? = nil) async throws -> String {
        var arguments = ["diff", "--no-ext-diff", "--no-textconv"]
        if let from {
            arguments.append(try checked(argument: from))
            if let to { arguments.append(try checked(argument: to)) }
        } else if await succeeds(["rev-parse", "--verify", "-q", "HEAD"]) {
            arguments.append("HEAD")
        }
        arguments.append("--")
        if let path { arguments.append(path) }
        return try await git(arguments)
    }

    /// Whether the file is there in a branch or commit.
    func has(_ path: String, in revision: String) async -> Bool {
        await succeeds(["cat-file", "-e", "\(revision):./\(path)"])
    }

    /// Writes out a commit's files, leaving the repository and its index alone.
    func export(_ revision: String, to copy: GitTreeCopy) async throws {
        let environment = ["GIT_INDEX_FILE": copy.scratch.appending(path: "index").path]
        try await git(["read-tree", try checked(argument: revision)], environment: environment)
        try await git(
            ["checkout-index", "--all", "--force", "--prefix=\(copy.root.path)/"],
            environment: environment
        )
    }

    // MARK: Committing

    func initialize() async throws {
        guard !exists else { return }
        // The bundled git has no templates to copy.
        let template = installation?.isBundled == true ? ["--template="] : []
        try await git(["init"] + template + ["--initial-branch=\(Self.defaultBranch)"])
        let ignore = root.appending(path: ".gitignore")
        if !FileManager.default.fileExists(atPath: ignore.path) {
            try Data(".DS_Store\n".utf8).write(to: ignore, options: .withoutOverwriting)
        }
    }

    /// Commits everything changed, or only what is at `paths`. A merge is always
    /// committed whole.
    func commit(_ message: String, paths: [String]? = nil) async throws {
        let environment = try await identity()
        let isMerging = operation() != nil
        if let paths, !isMerging {
            guard !paths.isEmpty else {
                throw GitFailure.message(String(localized: "Nothing is chosen to commit."))
            }
            // A path gone from both disk and index is already staged as removed.
            let present = try await git(["ls-files", "-z", "--cached", "--others", "--"] + paths)
                .split(separator: "\0").map(String.init)
            if !present.isEmpty { try await git(["add", "-A", "--"] + present) }
            try await git(["commit", "-m", message, "--only", "--"] + paths, environment: environment)
        } else {
            guard try await snapshot().conflicts.isEmpty else {
                throw GitFailure.message(String(localized: "Resolve the conflicts first."))
            }
            try await git(["add", "-A"])
            try await git(["commit", "-m", message], environment: environment)
        }
    }

    // MARK: Staging

    func stage(_ paths: [String]) async throws {
        guard !paths.isEmpty else { return }
        try await git(["add", "-A", "--"] + paths)
    }

    func unstage(_ paths: [String]) async throws {
        guard !paths.isEmpty else { return }
        if await succeeds(["rev-parse", "--verify", "-q", "HEAD"]) {
            try await git(["reset", "-q", "HEAD", "--"] + paths)
        } else {
            try await git(["rm", "--cached", "-q", "-r", "--"] + paths)
        }
    }

    /// Commits what is staged, or everything if nothing is. A merge is always
    /// committed whole.
    func commitStaged(_ message: String) async throws {
        let current = try await snapshot()
        guard current.operation == nil, !current.stagedChanges.isEmpty else {
            try await commit(message)
            return
        }
        try await git(["commit", "-m", message], environment: try await identity())
    }

    /// Drops what is not staged: a file git knows goes back to how the index has it,
    /// and one it does not goes to the Trash.
    func discard(_ change: GitSnapshot.Change) async throws {
        if change.unstaged == .untracked {
            try trash(root.appending(path: change.path))
        } else {
            try await git(["restore", "--worktree", "--", change.path])
        }
    }

    /// Makes a new commit undoing an earlier one, or does nothing if that conflicts.
    func revert(_ revision: String) async throws {
        let revision = try checked(argument: revision)
        let environment = try await identity()
        let outcome = try await execute(["revert", "--no-edit", revision], environment: environment)
        guard outcome.status == 0 else {
            if operation() != nil { _ = try? await git(["revert", "--abort"]) }
            throw GitFailure.message(outcome.message)
        }
    }

    /// Puts a file back as it was in `revision`, or else as last committed. A file
    /// never committed goes to the Trash.
    func restore(_ path: String, from revision: String? = nil) async throws {
        if let revision {
            try await git([
                "restore", "--source=\(try checked(argument: revision))", "--worktree", "--", path,
            ])
        } else if await has(path, in: "HEAD") {
            try await git(["restore", "--source=HEAD", "--staged", "--worktree", "--", path])
        } else {
            try await git(["rm", "--cached", "-q", "-f", "--ignore-unmatch", "--", path])
            let url = root.appending(path: path)
            if FileManager.default.fileExists(atPath: url.path) {
                try trash(url)
            }
        }
    }

    // MARK: Branches

    /// Starts a branch here, or at `start`, and moves to it.
    func createBranch(_ name: String, from start: String? = nil) async throws {
        var arguments = ["switch", "-c", try await checked(branch: name)]
        if let start { arguments.append(try checked(argument: start)) }
        try await git(arguments)
    }

    /// Moves to a branch. A remote's branch gets a local one that follows it.
    func switchBranch(_ branch: GitSnapshot.Branch) async throws {
        let name = try checked(argument: branch.name)
        try await git(branch.isRemote ? ["switch", "--track", name] : ["switch", name])
    }

    private func checkNotDefault(_ name: String) throws {
        guard name != Self.defaultBranch else {
            throw GitFailure.message(
                String(localized: "“\(Self.defaultBranch)” can't be renamed or deleted.")
            )
        }
    }

    func renameBranch(_ name: String, to new: String) async throws {
        try checkNotDefault(name)
        try await git(["branch", "-m", try checked(argument: name), try await checked(branch: new)])
    }

    /// Without `force`, git keeps a branch whose commits are nowhere else.
    func deleteBranch(_ name: String, force: Bool = false) async throws {
        try checkNotDefault(name)
        try await git(["branch", force ? "-D" : "-d", try checked(argument: name)])
    }

    // MARK: Merging

    func merge(_ revision: String) async throws -> MergeResult {
        let revision = try checked(argument: revision)
        let environment = try await identity()
        let outcome = try await execute(["merge", "--ff", "--no-edit", revision], environment: environment)
        return try await result(of: outcome)
    }

    private func result(of outcome: GitProcess.Outcome) async throws -> MergeResult {
        if outcome.status == 0 {
            return outcome.output.contains("Already up to date") ? .upToDate : .merged
        }
        guard case .merge = operation() else { throw GitFailure.message(outcome.message) }
        return .conflicts(try await snapshot().conflicts.map(\.path))
    }

    func abortMerge() async throws {
        try await git(["merge", "--abort"])
    }

    func resolve(_ path: String, _ resolution: Resolution) async throws {
        guard let change = try await snapshot().conflicts.first(where: { $0.path == path }) else {
            throw GitFailure.message(String(localized: "\(path) has no conflict."))
        }
        switch resolution {
        case .ours where change.isMissingInOurs, .theirs where change.isMissingInTheirs, .delete:
            try await git(["rm", "-q", "-f", "--", path])
        case .ours, .theirs:
            try await git(["checkout", "--\(resolution.rawValue)", "--", path])
            try await git(["add", "--", path])
        case .resolved:
            let text = (try? String(contentsOf: root.appending(path: path), encoding: .utf8)) ?? ""
            // Not `split`, which does not see lines that end with a carriage return.
            let lines = text.components(separatedBy: "\n")
            if lines.contains(where: { $0.hasPrefix("<<<<<<< ") })
                && lines.contains(where: { $0.hasPrefix(">>>>>>> ") })
            {
                throw GitFailure.message(String(localized: "\(path) still has conflict markers."))
            }
            try await git(["add", "-A", "--", path])
        }
    }

    /// Settles a conflict with the text the file is to have.
    func resolve(_ path: String, text: String) async throws {
        try Data(text.utf8).write(to: root.appending(path: path), options: .atomic)
        try await git(["add", "--", path])
    }

    // MARK: Remotes

    private func checked(url: String) throws -> String {
        let url = try checked(argument: url.trimmingCharacters(in: .whitespacesAndNewlines))
        let isLocal = url.hasPrefix("/") || url.hasPrefix("file://")
        // `user@host:path`, which is SSH without saying so.
        let isShort = url.wholeMatch(of: /[\w.-]+@[\w.-]+:.+/) != nil
        let isAddress = GitSettings.server(of: url) != nil || url.hasPrefix("ssh://") || isShort || isLocal
        // `::` names a helper program to run.
        guard isAddress, !url.contains("::") else {
            throw GitFailure.message(String(localized: "Use the remote's https or SSH address."))
        }
        return url
    }

    /// The app keeps to one remote.
    func addRemote(url: String) async throws {
        guard try await snapshot().remotes.isEmpty else {
            throw GitFailure.message(String(localized: "There is a remote already."))
        }
        try await git(["remote", "add", Self.remoteName, try checked(url: url)])
    }

    func setRemote(url: String) async throws {
        let (_, remote) = try await remote()
        try await git(["remote", "set-url", remote.name, try checked(url: url)])
    }

    func removeRemote() async throws {
        let (_, remote) = try await remote()
        try await git(["remote", "remove", remote.name])
    }

    /// Runs what talks to a remote, with the login kept for its server and no other.
    private func connect(
        _ arguments: [String],
        to remote: GitSnapshot.Remote,
        environment: [String: String] = [:]
    ) async throws -> GitProcess.Outcome {
        var environment = environment
        var config: [String] = []
        let server = GitSettings.server(of: remote.url)
        if let server, let credential = settings.credential(for: server) {
            // A login given to the app is used in place of any other. The token goes
            // by the environment, where listings of processes do not show it.
            environment["SCADIFIER_GIT_USERNAME"] = credential.username
            environment["SCADIFIER_GIT_TOKEN"] = credential.token
            config += [
                "credential.helper=",
                "credential.\(server).helper=!f() { test \"$1\" = get && "
                    + "printf 'username=%s\\npassword=%s\\n' \"$SCADIFIER_GIT_USERNAME\" "
                    + "\"$SCADIFIER_GIT_TOKEN\"; }; f",
            ]
        } else if server == "https://github.com", let gh = GitInstallation.gh {
            // Asked after the user's own helpers, if they have any.
            config.append("credential.\(server ?? "").helper=!'\(gh.path)' auth git-credential")
        }
        let outcome = try await execute(
            arguments,
            config: config,
            environment: environment,
            timeout: .seconds(600)
        )
        let refusals = [
            "Authentication failed", "could not read Username", "could not read Password",
            "terminal prompts disabled", "returned error: 403",
        ]
        if outcome.status != 0, let server, refusals.contains(where: outcome.errors.contains) {
            throw GitFailure.needsCredential(server: server)
        }
        return outcome
    }

    private func remote() async throws -> (GitSnapshot, GitSnapshot.Remote) {
        let snapshot = try await snapshot()
        guard let remote = snapshot.remote else {
            throw GitFailure.message(String(localized: "There is no remote. Add one first."))
        }
        return (snapshot, remote)
    }

    /// `quietly` for a fetch nobody asked for, which is to bring up no window asking
    /// for a login.
    func fetch(quietly: Bool = false) async throws {
        let (_, remote) = try await remote()
        let silence = ["GCM_INTERACTIVE": "never", "GIT_ASKPASS": "", "SSH_ASKPASS": ""]
        let outcome = try await connect(
            ["fetch", "--prune", remote.name],
            to: remote,
            environment: quietly ? silence : [:]
        )
        guard outcome.status == 0 else { throw GitFailure.message(outcome.message) }
    }

    /// Fetches the current branch from the remote and merges it in.
    func pull() async throws -> MergeResult {
        let (snapshot, remote) = try await remote()
        guard let branch = snapshot.branch else {
            throw GitFailure.message(String(localized: "Switch to a branch first."))
        }
        // The branch followed on this remote, which may go by another name there.
        let prefix = remote.name + "/"
        let followed = snapshot.upstream.flatMap {
            $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : nil
        }
        let outcome = try await connect(
            ["pull", "--no-rebase", "--ff", "--no-edit", remote.name, followed ?? branch],
            to: remote,
            environment: try await identity()
        )
        return try await result(of: outcome)
    }

    /// Sends the current branch, which follows the remote's from then on.
    func push() async throws {
        let (snapshot, remote) = try await remote()
        guard let branch = snapshot.branch, !snapshot.commits.isEmpty else {
            throw GitFailure.message(String(localized: "There is nothing to push yet."))
        }
        let outcome = try await connect(["push", "--set-upstream", remote.name, branch], to: remote)
        guard outcome.status == 0 else { throw GitFailure.message(outcome.message) }
    }
}
