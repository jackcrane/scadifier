import Foundation

/// The repository in one folder, and what the app does with it. Only a folder with
/// a `.git` of its own counts: the sandbox does not reach one further up.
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

    static let defaultBranch = "main"
    private static let commitLimit = 100

    let root: URL

    var exists: Bool {
        FileManager.default.fileExists(atPath: root.appending(path: ".git").path)
    }

    // MARK: Running

    /// Settings that hold whatever the repository's own say. A folder from someone
    /// else is not to run programs of its choosing.
    private static let fixed = [
        "core.hooksPath=/dev/null", "core.fsmonitor=false", "core.quotePath=false",
        "init.defaultBranch=\(defaultBranch)", "commit.gpgSign=false", "tag.gpgSign=false",
        "credential.helper=",
    ]

    private func execute(
        _ arguments: [String],
        config: [String] = [],
        environment: [String: String] = [:],
        timeout: Duration = .seconds(60)
    ) async throws -> GitProcess.Outcome {
        let settings = (Self.fixed + config).flatMap { ["-c", $0] }
        return try await GitProcess.run(
            settings + ["--literal-pathspecs"] + arguments,
            in: root,
            environment: environment,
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

    /// Who to commit as: the repository's own setting if it has one, or else the
    /// one set in the app.
    private func identity() async throws -> [String: String] {
        let named = await succeeds(["config", "--get", "user.name"])
        let mailed = await succeeds(["config", "--get", "user.email"])
        if named, mailed { return [:] }
        guard let identity = GitSettings().identity else { throw GitFailure.needsIdentity }
        return [
            "GIT_AUTHOR_NAME": identity.name, "GIT_AUTHOR_EMAIL": identity.email,
            "GIT_COMMITTER_NAME": identity.name, "GIT_COMMITTER_EMAIL": identity.email,
        ]
    }

    /// A name given by someone, kept from being read as an option.
    private func checked(branch name: String) async throws -> String {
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
        snapshot.remotes = GitSnapshot.remotes(from: try await git(["remote", "-v"]))
        snapshot.operation = operation()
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
            let quoted = first.split(separator: "'", omittingEmptySubsequences: false)
            return .merge(source: quoted.count > 2 ? String(quoted[1]) : String(first))
        }
        if has("rebase-merge") || has("rebase-apply") { return .other("rebase") }
        if has("CHERRY_PICK_HEAD") { return .other("cherry-pick") }
        if has("REVERT_HEAD") { return .other("revert") }
        return nil
    }

    func log(limit: Int, revision: String? = nil, path: String? = nil) async throws -> [GitSnapshot.Commit] {
        var arguments = ["log", "-n", "\(limit)", "--format=\(GitSnapshot.logFormat)"]
        if let revision { arguments.append(try checked(argument: revision)) }
        arguments.append("--")
        if let path { arguments.append(path) }
        return GitSnapshot.commits(from: try await git(arguments))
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

    // MARK: Committing

    func initialize() async throws {
        guard !exists else { return }
        try await git(["init", "--template=", "--initial-branch=\(Self.defaultBranch)"])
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
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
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

    func renameBranch(_ name: String, to new: String) async throws {
        try await git(["branch", "-m", try checked(argument: name), try await checked(branch: new)])
    }

    /// Without `force`, git keeps a branch whose commits are nowhere else.
    func deleteBranch(_ name: String, force: Bool = false) async throws {
        try await git(["branch", force ? "-D" : "-d", try checked(argument: name)])
    }

    // MARK: Merging

    func merge(_ revision: String) async throws -> MergeResult {
        let revision = try checked(argument: revision)
        let environment = try await identity()
        let outcome = try await execute(["merge", "--no-edit", revision], environment: environment)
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
            let lines = text.split(separator: "\n")
            if lines.contains(where: { $0.hasPrefix("<<<<<<< ") })
                && lines.contains(where: { $0.hasPrefix(">>>>>>> ") })
            {
                throw GitFailure.message(String(localized: "\(path) still has conflict markers."))
            }
            try await git(["add", "-A", "--", path])
        }
    }

    // MARK: Remotes

    private func checked(url: String) throws -> String {
        let url = try checked(argument: url.trimmingCharacters(in: .whitespacesAndNewlines))
        let isLocal = url.hasPrefix("/") || url.hasPrefix("file://")
        guard GitSettings.server(of: url) != nil || isLocal else {
            throw GitFailure.message(
                String(localized: "Use the remote's https address. SSH remotes aren't supported.")
            )
        }
        return url
    }

    func addRemote(_ name: String, url: String) async throws {
        try await git(["remote", "add", try checked(argument: name), try checked(url: url)])
    }

    func setRemote(_ name: String, url: String) async throws {
        try await git(["remote", "set-url", try checked(argument: name), try checked(url: url)])
    }

    func removeRemote(_ name: String) async throws {
        try await git(["remote", "remove", try checked(argument: name)])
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
        if let server, let credential = GitSettings().credential(for: server) {
            // The token goes by the environment, where other processes' listings
            // do not show it.
            environment["SCADIFIER_GIT_USERNAME"] = credential.username
            environment["SCADIFIER_GIT_TOKEN"] = credential.token
            config.append(
                "credential.\(server).helper=!f() { test \"$1\" = get && "
                    + "printf 'username=%s\\npassword=%s\\n' \"$SCADIFIER_GIT_USERNAME\" "
                    + "\"$SCADIFIER_GIT_TOKEN\"; }; f"
            )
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

    private func remote(named name: String?) async throws -> (GitSnapshot, GitSnapshot.Remote) {
        let snapshot = try await snapshot()
        let found = name.map { name in snapshot.remotes.first { $0.name == name } } ?? snapshot.defaultRemote
        guard let found else {
            throw GitFailure.message(
                name.map { String(localized: "There is no remote named \($0).") }
                    ?? String(localized: "There is no remote. Add one first.")
            )
        }
        return (snapshot, found)
    }

    func fetch(_ name: String? = nil) async throws {
        let (_, remote) = try await remote(named: name)
        let outcome = try await connect(["fetch", "--prune", remote.name], to: remote)
        guard outcome.status == 0 else { throw GitFailure.message(outcome.message) }
    }

    /// Fetches the current branch from the remote and merges it in.
    func pull(_ name: String? = nil) async throws -> MergeResult {
        let (snapshot, remote) = try await remote(named: name)
        guard let branch = snapshot.branch else {
            throw GitFailure.message(String(localized: "Switch to a branch first."))
        }
        // The branch followed on this remote, which may go by another name there.
        let prefix = remote.name + "/"
        let followed = snapshot.upstream.flatMap {
            $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : nil
        }
        let outcome = try await connect(
            ["pull", "--no-rebase", "--no-edit", remote.name, followed ?? branch],
            to: remote,
            environment: try await identity()
        )
        return try await result(of: outcome)
    }

    /// Sends the current branch, which follows the remote's from then on.
    func push(_ name: String? = nil) async throws {
        let (snapshot, remote) = try await remote(named: name)
        guard let branch = snapshot.branch, !snapshot.commits.isEmpty else {
            throw GitFailure.message(String(localized: "There is nothing to push yet."))
        }
        let outcome = try await connect(["push", "--set-upstream", remote.name, branch], to: remote)
        guard outcome.status == 0 else { throw GitFailure.message(outcome.message) }
    }
}
