import Foundation

/// The assistant's git tools. As with its others, failures are answers it can act
/// on.
struct AgentGitTools {
    struct Result {
        var answer: ToolResult
        /// Files in the folder are no longer as they were.
        var wroteFiles = false
        /// With changes that want checking before the task is done.
        var needsChecking = false
    }

    private static let maximumOutput = 30_000

    let git: any AgentGit

    private var model: GitModel { git.model }

    private struct Refusal: Error {
        let message: String
    }

    func run(_ call: ToolUse) async throws -> Result {
        do {
            guard GitProcess.isAvailable else { throw GitFailure.unavailable }
            if call.name == "git_init" { return try await initialize() }
            guard model.repository.exists else {
                throw Refusal(message: "This project has no git repository. git_init makes one.")
            }
            switch call.name {
            case "git_status": return try await status()
            case "git_log": return try await log(call.input)
            case "git_diff": return try await diff(call.input)
            case "git_commit": return try await commit(call.input)
            case "git_branch": return try await branch(call.input)
            case "git_merge": return try await merge(call.input)
            case "git_resolve": return try await resolve(call.input)
            case "git_restore": return try await restore(call.input)
            case "git_remote": return try await remote(call.input)
            case "git_sync": return try await sync(call.input)
            default: throw Refusal(message: "There is no tool named \(call.name).")
            }
        } catch let refusal as Refusal {
            return Result(answer: .error(refusal.message))
        } catch GitFailure.needsIdentity {
            return Result(
                answer: .error(
                    "No name and email are set for commits. Ask the user to set them in Settings ▸ Git, "
                        + "or to make one commit from the Git panel."
                )
            )
        } catch GitFailure.needsCredential(let server) {
            return Result(
                answer: .error(
                    "\(server) needs a login, which only the user can give: in the Git panel, right-click "
                        + "the remote and choose Log In…. Never ask them to type a token in the chat."
                )
            )
        } catch let failure as GitFailure {
            // It may have got part of the way.
            git.filesWritten()
            return Result(answer: .error(failure.localizedDescription), wroteFiles: true)
        }
    }

    private func string(_ input: JSONValue, _ key: String) throws -> String {
        guard let value = input[key]?.stringValue, !value.isEmpty else {
            throw Refusal(message: "`\(key)` is required.")
        }
        return value
    }

    private func requireSaved() throws {
        let unsaved = git.unsavedFiles
        guard unsaved.isEmpty else {
            throw Refusal(
                message: "These files have unsaved changes: \(unsaved.joined(separator: ", ")). "
                    + "Ask the user to save or discard them first."
            )
        }
    }

    private func snapshot() async throws -> GitSnapshot {
        try await model.perform { try await $0.snapshot() }
    }

    private func capped(_ text: String) -> String {
        text.count <= Self.maximumOutput
            ? text : String(text.prefix(Self.maximumOutput)) + "\n[cut off: narrow it with `path`]"
    }

    private func described(_ commit: GitSnapshot.Commit) -> JSONValue {
        [
            "commit": .string(commit.short), "author": .string(commit.author),
            "date": .string(commit.date.formatted(.iso8601)), "message": .string(commit.subject),
        ]
    }

    private func summary(_ snapshot: GitSnapshot) -> [String: JSONValue] {
        var result: [String: JSONValue] = [
            "branch": snapshot.branch.map(JSONValue.string) ?? "(detached HEAD)",
            "branches": .array(snapshot.localBranches.map { .string($0.name) }),
            "remote_branches": .array(snapshot.remoteBranches.map { .string($0.name) }),
            "remotes": .array(snapshot.remotes.map { ["name": .string($0.name), "url": .string($0.url)] }),
            "changes": .array(
                snapshot.changes.prefix(200).map { change in
                    var value: [String: JSONValue] = [
                        "path": .string(change.path), "status": .string(change.kind.rawValue),
                    ]
                    value["was"] = change.original.map(JSONValue.string)
                    if change.kind == .conflicted {
                        if change.isMissingInOurs { value["deleted_in"] = "ours" }
                        if change.isMissingInTheirs { value["deleted_in"] = "theirs" }
                    }
                    return .object(value)
                }
            ),
            "recent_commits": .array(snapshot.commits.prefix(5).map(described)),
        ]
        if let upstream = snapshot.upstream {
            result["upstream"] = .string(upstream)
            result["ahead"] = .int(snapshot.ahead)
            result["behind"] = .int(snapshot.behind)
        }
        switch snapshot.operation {
        case .merge(let source): result["merging"] = .string(source)
        case .other(let name): result["in_progress"] = .string(name)
        case nil: break
        }
        let unsaved = git.unsavedFiles
        if !unsaved.isEmpty { result["unsaved_files"] = .array(unsaved.map(JSONValue.string)) }
        return result
    }

    private func answer(
        _ more: [String: JSONValue] = [:],
        wroteFiles: Bool = false,
        needsChecking: Bool = false
    ) async throws -> Result {
        if wroteFiles { git.filesWritten() }
        let value = summary(try await snapshot()).merging(more) { $1 }
        return Result(answer: .json(.object(value)), wroteFiles: wroteFiles, needsChecking: needsChecking)
    }

    // MARK: Reading

    private func initialize() async throws -> Result {
        guard !model.repository.exists else {
            throw Refusal(message: "There is a repository already. See git_status.")
        }
        try await model.perform { try await $0.initialize() }
        git.filesWritten()
        return try await answer(["initialized": true])
    }

    private func status() async throws -> Result {
        try await answer()
    }

    private func log(_ input: JSONValue) async throws -> Result {
        let limit = min(max(input["limit"]?.intValue ?? 20, 1), 100)
        let revision = input["revision"]?.stringValue
        let path = input["path"]?.stringValue
        let commits = try await model.perform {
            try await $0.log(limit: limit, revision: revision, path: path)
        }
        return Result(answer: .json(["commits": .array(commits.map(described))]))
    }

    private func diff(_ input: JSONValue) async throws -> Result {
        let from = input["from"]?.stringValue
        let to = input["to"]?.stringValue
        let path = input["path"]?.stringValue
        let text = try await model.perform { try await $0.diff(from: from, to: to, path: path) }
        // New files are not in a diff until committed.
        let new = from == nil ? try await snapshot().changes.filter { $0.kind == .untracked }.map(\.path) : []
        var lines = text.isEmpty ? "No differences in tracked files." : capped(text)
        if !new.isEmpty { lines += "\nUntracked (read_file shows them): " + new.joined(separator: ", ") }
        return Result(answer: .text(lines))
    }

    // MARK: Changing

    private func commit(_ input: JSONValue) async throws -> Result {
        let message = try string(input, "message")
        let paths = input["paths"]?.arrayValue?.compactMap(\.stringValue)
        try requireSaved()
        try await model.perform { try await $0.commit(message, paths: paths?.isEmpty == false ? paths : nil) }
        return try await answer(["committed": true])
    }

    private func branch(_ input: JSONValue) async throws -> Result {
        let action = try string(input, "action")
        let name = try string(input, "name")
        switch action {
        case "create":
            let start = input["from"]?.stringValue
            if start != nil { try requireSaved() }
            try await model.perform { try await $0.createBranch(name, from: start) }
            return try await answer(wroteFiles: start != nil)
        case "switch":
            try requireSaved()
            let branches = try await snapshot().branches
            guard let found = branches.first(where: { $0.name == name }) else {
                throw Refusal(message: "There is no branch named \(name).")
            }
            try await model.perform { try await $0.switchBranch(found) }
            return try await answer(wroteFiles: true)
        case "rename":
            let new = try string(input, "new_name")
            try await model.perform { try await $0.renameBranch(name, to: new) }
            return try await answer()
        case "delete":
            let force = input["force"]?.boolValue == true
            if force,
                !git.confirm(
                    String(localized: "Let the assistant delete “\(name)”?"),
                    String(localized: "Commits that are only on this branch may be lost."),
                    button: String(localized: "Delete")
                )
            {
                throw Refusal(message: "The user declined. Leave the branch.")
            }
            try await model.perform { try await $0.deleteBranch(name, force: force) }
            return try await answer()
        default:
            throw Refusal(message: "`action` must be create, switch, rename or delete.")
        }
    }

    private func merged(_ result: GitRepository.MergeResult) async throws -> Result {
        switch result {
        case .upToDate: return try await answer(["result": "already_up_to_date"])
        case .merged: return try await answer(["result": "merged"], wroteFiles: true, needsChecking: true)
        case .conflicts(let paths):
            return try await answer(
                [
                    "result": "conflicts", "conflicts": .array(paths.map(JSONValue.string)),
                    "next":
                        "Resolve each with edit_file then git_resolve, or with ours or theirs. Then git_commit.",
                ],
                wroteFiles: true,
                needsChecking: true
            )
        }
    }

    private func merge(_ input: JSONValue) async throws -> Result {
        try requireSaved()
        if input["abort"]?.boolValue == true {
            try await model.perform { try await $0.abortMerge() }
            return try await answer(["result": "aborted"], wroteFiles: true)
        }
        let branch = try string(input, "branch")
        return try await merged(try await model.perform { try await $0.merge(branch) })
    }

    private func resolve(_ input: JSONValue) async throws -> Result {
        let path = try string(input, "path")
        guard let resolution = GitRepository.Resolution(rawValue: try string(input, "resolution")) else {
            throw Refusal(message: "`resolution` must be ours, theirs, resolved or delete.")
        }
        try requireSaved()
        try await model.perform { try await $0.resolve(path, resolution) }
        return try await answer(wroteFiles: true, needsChecking: true)
    }

    private func restore(_ input: JSONValue) async throws -> Result {
        let path = try string(input, "path")
        let revision = input["from"]?.stringValue
        if let problem = ProjectCheck.problem(withPath: path) { throw Refusal(message: problem) }
        try requireSaved()
        guard
            git.confirm(
                String(localized: "Let the assistant overwrite “\(path)”?"),
                revision.map { String(localized: "It will be as it was at \($0).") }
                    ?? String(localized: "Its uncommitted changes will be discarded."),
                button: String(localized: "Overwrite")
            )
        else { throw Refusal(message: "The user declined. Leave the file.") }
        try await model.perform { try await $0.restore(path, from: revision) }
        return try await answer(wroteFiles: true, needsChecking: true)
    }

    // MARK: Remotes

    private func remote(_ input: JSONValue) async throws -> Result {
        let action = try string(input, "action")
        let name = try string(input, "name")
        switch action {
        case "add", "set_url":
            let url = try string(input, "url")
            guard
                git.confirm(
                    String(localized: "Let the assistant point “\(name)” at this address?"),
                    url,
                    button: String(localized: "Allow")
                )
            else { throw Refusal(message: "The user declined.") }
            try await model.perform {
                action == "add"
                    ? try await $0.addRemote(name, url: url) : try await $0.setRemote(name, url: url)
            }
        case "remove":
            try await model.perform { try await $0.removeRemote(name) }
        default:
            throw Refusal(message: "`action` must be add, set_url or remove.")
        }
        return try await answer()
    }

    private func sync(_ input: JSONValue) async throws -> Result {
        let action = try string(input, "action")
        let name = input["remote"]?.stringValue
        switch action {
        case "fetch":
            try await model.perform { try await $0.fetch(name) }
            return try await answer(["result": "fetched"])
        case "pull":
            try requireSaved()
            return try await merged(try await model.perform { try await $0.pull(name) })
        case "push":
            let current = try await snapshot()
            let target = name ?? current.defaultRemote?.name ?? ""
            guard
                git.confirm(
                    String(localized: "Let the assistant push to “\(target)”?"),
                    String(localized: "This sends the branch “\(current.branch ?? "")” to the server."),
                    button: String(localized: "Push")
                )
            else { throw Refusal(message: "The user declined to push.") }
            try await model.perform { try await $0.push(name) }
            return try await answer(["result": "pushed"])
        default:
            throw Refusal(message: "`action` must be fetch, pull or push.")
        }
    }
}
