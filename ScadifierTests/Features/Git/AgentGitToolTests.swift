import Foundation
import Testing

@testable import Scadifier

private final class StubGit: AgentGit {
    let model: GitModel
    var unsavedFiles: [String] = []
    var allows = true
    private(set) var questions: [String] = []
    private(set) var writes = 0

    init(_ repository: GitRepository) {
        model = GitModel(repository: repository)
    }

    func filesWritten() { writes += 1 }

    func confirm(_ title: String, _ detail: String, button: String) -> Bool {
        questions.append(title)
        return allows
    }
}

/// What the assistant may do with a repository, and what it must ask about first.
@Suite(.quick(.seconds(30)))
struct AgentGitToolTests {
    private func run(_ git: StubGit, _ name: String, _ input: JSONValue = [:]) async throws
        -> AgentGitTools.Result
    {
        let block: JSONValue = ["type": "tool_use", "id": "t", "name": .string(name), "input": input]
        return try await AgentGitTools(git: git).run(try #require(ToolUse(block)))
    }

    private func text(_ result: AgentGitTools.Result) -> String {
        result.answer.content.compactMap { $0["text"]?.stringValue }.joined()
    }

    @Test func needsARepositoryFirst() async throws {
        let sandbox = try GitSandbox()
        let git = StubGit(sandbox.repository)
        let refused = try await run(git, "git_status")
        #expect(refused.answer.isError)
        #expect(text(refused).contains("git_init"))
        #expect(!(try await run(git, "git_init")).answer.isError)
        #expect(sandbox.repository.exists)
        #expect(try await run(git, "git_init").answer.isError)
    }

    @Test func willNotCommitAroundUnsavedWork() async throws {
        let sandbox = try GitSandbox()
        _ = try await sandbox.committed()
        try sandbox.write("changed\n", to: "main.scad")
        let git = StubGit(sandbox.repository)
        git.unsavedFiles = ["main.scad"]
        for (name, input): (String, JSONValue) in [
            ("git_commit", ["message": "m"]),
            ("git_branch", ["action": "switch", "name": "main"]),
            ("git_merge", ["branch": "main"]),
            ("git_restore", ["path": "main.scad"]),
        ] {
            let result = try await run(git, name, input)
            #expect(result.answer.isError, "\(name)")
            #expect(text(result).contains("unsaved"), "\(name)")
        }
        #expect(sandbox.read("main.scad") == "changed\n")
        git.unsavedFiles = []
        #expect(!(try await run(git, "git_commit", ["message": "m"])).answer.isError)
    }

    @Test func saysWhenAMergeNeedsSettlingAndSettlesIt() async throws {
        let sandbox = try GitSandbox()
        _ = try await sandbox.diverged()
        let git = StubGit(sandbox.repository)
        let merged = try await run(git, "git_merge", ["branch": "idea"])
        #expect(!merged.answer.isError)
        #expect(merged.wroteFiles)
        #expect(merged.needsChecking)
        #expect(text(merged).contains("\"result\":\"conflicts\""))
        #expect(git.writes == 1)

        #expect(
            try await run(git, "git_resolve", ["path": "main.scad", "resolution": "resolved"]).answer.isError
        )
        try sandbox.write("cube(25);\n", to: "main.scad")
        let resolved = try await run(git, "git_resolve", ["path": "main.scad", "resolution": "resolved"])
        #expect(!resolved.answer.isError)
        #expect(!(try await run(git, "git_commit", ["message": "Merge idea"])).answer.isError)
        #expect(try await sandbox.repository.snapshot().operation == nil)
    }

    @Test func asksBeforeWhatCannotBeTakenBack() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed()
        let remote = try await sandbox.bareRemote()
        try await repository.addRemote(url: remote.path)
        try await repository.createBranch("keep")
        try sandbox.write("k\n", to: "k.scad")
        try await repository.commit("K")
        try await repository.switchBranch(.init(name: "main", isRemote: false))
        try sandbox.write("changed\n", to: "main.scad")

        let git = StubGit(repository)
        git.allows = false
        let refusals: [(String, JSONValue)] = [
            ("git_sync", ["action": "push"]),
            ("git_restore", ["path": "main.scad"]),
            ("git_branch", ["action": "delete", "name": "keep", "force": true]),
            ("git_remote", ["action": "set_url", "url": "https://example.com/x.git"]),
        ]
        for (name, input) in refusals {
            #expect(try await run(git, name, input).answer.isError, "\(name)")
        }
        #expect(git.questions.count == refusals.count)
        let snapshot = try await repository.snapshot()
        #expect(snapshot.remote?.url == remote.path)
        #expect(snapshot.localBranches.map(\.name) == ["keep", "main"])
        #expect(sandbox.read("main.scad") == "changed\n")
        #expect(try await sandbox.run(["ls-remote", remote.path]).isEmpty)

        git.allows = true
        #expect(!(try await run(git, "git_sync", ["action": "push"])).answer.isError)
        #expect(!(try await sandbox.run(["ls-remote", remote.path])).isEmpty)
    }

    @Test func refusesToLeaveTheProjectOrLoseMain() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed()
        let git = StubGit(repository)
        let calls: [(String, JSONValue)] = [
            ("git_restore", ["path": "../outside.scad"]),
            ("git_branch", ["action": "delete", "name": "main", "force": true]),
            ("git_branch", ["action": "rename", "name": "main", "new_name": "x"]),
            ("git_branch", ["action": "switch", "name": "missing"]),
            ("git_branch", ["action": "unknown", "name": "x"]),
            ("git_resolve", ["path": "main.scad", "resolution": "sideways"]),
            ("git_commit", [:]),
            ("git_sync", ["action": "pull"]),
        ]
        for (name, input) in calls {
            #expect(try await run(git, name, input).answer.isError, "\(name) \(input.text)")
        }
        #expect(try await repository.snapshot().localBranches.map(\.name) == ["main"])
    }

    @Test func tellsTheAssistantHowTheUserSaysWhoTheyAre() async throws {
        let sandbox = try GitSandbox(identity: false)
        try await sandbox.repository.initialize()
        let result = try await run(StubGit(sandbox.repository), "git_commit", ["message": "m"])
        #expect(result.answer.isError)
        // With the user's own git, the app has nowhere to set them.
        #expect(text(result).contains("git config --global"))
    }

    /// Every git tool the model is offered is one the app carries out.
    @Test func carriesOutEveryToolItOffers() async throws {
        let url = try #require(Bundle.main.url(forResource: "AgentTools", withExtension: "json"))
        let tools = try #require(try JSONValue.parse(Data(contentsOf: url)).arrayValue)
        let names = tools.compactMap { $0["name"]?.stringValue }.filter { $0.hasPrefix("git_") }
        #expect(names.count == 11)
        let sandbox = try GitSandbox()
        _ = try await sandbox.committed()
        let git = StubGit(sandbox.repository)
        git.allows = false
        for name in names {
            #expect(!text(try await run(git, name)).contains("There is no tool"), "\(name)")
        }
    }
}
