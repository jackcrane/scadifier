import Foundation
import Testing

@testable import Scadifier

private typealias Branch = GitSnapshot.Branch

private let main = Branch(name: "main", isRemote: false)

/// Against real repositories, with both the user's git and the bundled one.
@Suite(.quick(.seconds(30)))
struct GitRepositoryTests {
    // MARK: Starting

    @Test(arguments: GitSandbox.Git.allCases)
    func initializesOnMainWithNothingCommitted(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        let repository = sandbox.repository
        #expect(!repository.exists)
        try sandbox.write("cube();\n", to: "main.scad")
        try await repository.initialize()
        let snapshot = try await repository.snapshot()
        #expect(repository.exists)
        #expect(snapshot.branch == "main")
        #expect(snapshot.commits.isEmpty)
        #expect(snapshot.graph.rows.isEmpty)
        #expect(snapshot.changes.map(\.path) == [".gitignore", "main.scad"])
        #expect(sandbox.read(".gitignore") == ".DS_Store\n")
    }

    @Test func keepsAnExistingIgnoreFile() async throws {
        let sandbox = try GitSandbox()
        try sandbox.write("*.stl\n", to: ".gitignore")
        try await sandbox.repository.initialize()
        #expect(sandbox.read(".gitignore") == "*.stl\n")
    }

    /// A project inside another repository is not that repository.
    @Test func doesNotSeeARepositoryAbove() async throws {
        let sandbox = try GitSandbox()
        _ = try await sandbox.committed()
        try sandbox.write("x", to: "sub/a.scad")
        #expect(!sandbox.repository(at: sandbox.project.appending(path: "sub")).exists)
    }

    // MARK: Staging and committing

    @Test(arguments: GitSandbox.Git.allCases)
    func commitsOnlyWhatIsStaged(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        let repository = try await sandbox.committed(["a.scad": "a\n", "b.scad": "b\n"])
        try sandbox.write("a2\n", to: "a.scad")
        try sandbox.write("b2\n", to: "b.scad")
        try await repository.stage(["a.scad"])
        try await repository.commitStaged("Only a")
        let snapshot = try await repository.snapshot()
        #expect(snapshot.commits.map(\.subject) == ["Only a", "Initial commit"])
        #expect(snapshot.changes.map(\.path) == ["b.scad"])
        #expect(sandbox.read("b.scad") == "b2\n")
    }

    @Test func commitsEverythingWhenNothingIsStaged() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed(["a.scad": "a\n", "b.scad": "b\n"])
        try sandbox.write("a2\n", to: "a.scad")
        try FileManager.default.removeItem(at: sandbox.project.appending(path: "b.scad"))
        try sandbox.write("c\n", to: "parts/c.scad")
        try await repository.commitStaged("All of it")
        #expect(try await repository.snapshot().changes.isEmpty)
    }

    @Test(arguments: GitSandbox.Git.allCases)
    func stagesAndUnstagesBeforeAndAfterTheFirstCommit(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        let repository = sandbox.repository
        try await repository.initialize()
        try sandbox.write("a\n", to: "a.scad")
        for isCommitted in [false, true] {
            try await repository.stage(["a.scad"])
            var change = try await repository.snapshot().changes.first { $0.path == "a.scad" }
            #expect(change?.staged != nil, "committed: \(isCommitted)")
            #expect(change?.unstaged == nil)
            try await repository.unstage(["a.scad"])
            change = try await repository.snapshot().changes.first { $0.path == "a.scad" }
            #expect(change?.staged == nil, "committed: \(isCommitted)")
            #expect(change?.unstaged != nil)
            #expect(sandbox.exists("a.scad"))
            if !isCommitted {
                try await repository.commit("One")
                try sandbox.write("a2\n", to: "a.scad")
            }
        }
    }

    @Test func unstagesBothHalvesOfARename() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed(["old.scad": "cube(1);\ncube(2);\n"])
        try FileManager.default.moveItem(
            at: sandbox.project.appending(path: "old.scad"),
            to: sandbox.project.appending(path: "new.scad")
        )
        try await repository.stage(["old.scad", "new.scad"])
        let renamed = try #require(try await repository.snapshot().changes.first)
        #expect(renamed.kind == .renamed)
        try await repository.unstage([renamed.path, try #require(renamed.original)])
        #expect(try await repository.snapshot().stagedChanges.isEmpty)
    }

    /// Names git would read as patterns or options are only names.
    @Test(arguments: GitSandbox.Git.allCases)
    func takesAwkwardFileNamesLiterally(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        let names = ["my lid.scad", "[a].scad", "a.scad", "*.scad", "-n.scad", "déjà vu.scad", ":x.scad"]
        let repository = try await sandbox.committed(
            Dictionary(uniqueKeysWithValues: names.map { ($0, "one\n") })
        )
        for name in names {
            try sandbox.write("two\n", to: name)
        }
        try await repository.stage(["[a].scad", "*.scad"])
        let snapshot = try await repository.snapshot()
        #expect(snapshot.stagedChanges.map(\.path).sorted() == ["*.scad", "[a].scad"])
        let patch = try await repository.patch(of: snapshot.changes)
        #expect(Set(patch.files.map(\.path)) == Set(names))
    }

    @Test func commitsChosenPathsLeavingTheRest() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed(["a.scad": "a\n", "b.scad": "b\n"])
        try sandbox.write("a2\n", to: "a.scad")
        try sandbox.write("b2\n", to: "b.scad")
        try sandbox.write("new\n", to: "new.scad")
        try await repository.stage(["b.scad"])
        try await repository.commit("Two of them", paths: ["a.scad", "new.scad"])
        #expect(try await repository.snapshot().changes.map(\.path) == ["b.scad"])
        await #expect(throws: GitFailure.self) { try await repository.commit("None", paths: []) }
    }

    @Test func discardsOnlyWhatIsNotStaged() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed(["a.scad": "committed\n"])
        try sandbox.write("staged\n", to: "a.scad")
        try await repository.stage(["a.scad"])
        try sandbox.write("unstaged\n", to: "a.scad")
        try sandbox.write("never committed\n", to: "new.scad")
        for change in try await repository.snapshot().unstagedChanges {
            try await repository.discard(change)
        }
        #expect(sandbox.read("a.scad") == "staged\n")
        #expect(!sandbox.exists("new.scad"))
        // Gone to the Trash, not for good.
        #expect(try FileManager.default.contentsOfDirectory(atPath: sandbox.trashed.path).count == 1)
    }

    @Test func restoresAFileToItsLastCommitOrAnEarlierOne() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed(["a.scad": "one\n"])
        try sandbox.write("two\n", to: "a.scad")
        try await repository.commit("Two")
        try sandbox.write("three\n", to: "a.scad")
        try await repository.stage(["a.scad"])
        try await repository.restore("a.scad")
        #expect(sandbox.read("a.scad") == "two\n")
        #expect(try await repository.snapshot().changes.isEmpty)
        try await repository.restore("a.scad", from: "HEAD~1")
        #expect(sandbox.read("a.scad") == "one\n")
        try sandbox.write("new\n", to: "new.scad")
        try await repository.stage(["new.scad"])
        try await repository.restore("new.scad")
        #expect(!sandbox.exists("new.scad"))
        #expect(try await repository.snapshot().changes.map(\.path) == ["a.scad"])
    }

    // MARK: Identity and safety

    @Test(arguments: GitSandbox.Git.allCases)
    func asksWhoIsCommittingWhenNobodySays(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git, identity: false)
        let repository = sandbox.repository
        try await repository.initialize()
        await #expect(throws: GitFailure.needsIdentity) { try await repository.commit("x") }
    }

    /// The app's name and email are for the bundled git alone.
    @Test func neverNamesTheUserForTheirOwnGit() async throws {
        let sandbox = try GitSandbox(.installed, identity: false)
        sandbox.settings.identity = .init(name: "From The App", email: "app@example.com")
        let repository = sandbox.repository
        try await repository.initialize()
        await #expect(throws: GitFailure.needsIdentity) { try await repository.commit("x") }
    }

    @Test func namesTheCommitterFromTheAppForTheBundledGit() async throws {
        let sandbox = try GitSandbox(.bundled)
        let repository = try await sandbox.committed()
        #expect(try await repository.log(limit: 1).first?.author == "Test Person")
    }

    @Test(arguments: GitSandbox.Git.allCases)
    func readsTheUsersOwnNameForSettings(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git, identity: false)
        let installation = try #require(git.installation)
        let environment = sandbox.repository.environment
        #expect(await installation.globalSetting("user.name", environment: environment) == nil)
        try sandbox.write("[user]\n\tname = Someone Else\n", to: "gitconfig", in: sandbox.folder)
        #expect(await installation.globalSetting("user.name", environment: environment) == "Someone Else")
    }

    @Test(arguments: GitSandbox.Git.allCases)
    func prefersGitsOwnIdentityToTheApps(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        try sandbox.write(
            "[user]\n\tname = From Config\n\temail = config@example.com\n",
            to: "gitconfig",
            in: sandbox.folder
        )
        let repository = try await sandbox.committed()
        #expect(try await repository.log(limit: 1).first?.author == "From Config")
    }

    /// A folder from someone else must not run programs just by being used.
    @Test(arguments: GitSandbox.Git.allCases)
    func runsNeitherHooksNorAFileSystemMonitor(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        let repository = try await sandbox.committed()
        let marker = sandbox.folder.appending(path: "ran")
        let script = "#!/bin/sh\ntouch '\(marker.path)'\n"
        for name in ["pre-commit", "post-commit", "post-checkout"] {
            try sandbox.write(script, to: ".git/hooks/\(name)")
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: sandbox.project.appending(path: ".git/hooks/\(name)").path
            )
        }
        try await sandbox.run(
            ["config", "core.fsmonitor", sandbox.project.appending(path: ".git/hooks/pre-commit").path]
        )
        try sandbox.write("changed\n", to: "main.scad")
        _ = try await repository.snapshot()
        try await repository.commit("x")
        try await repository.createBranch("other")
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    @Test(arguments: [
        "-f", "--orphan", "--upload-pack=touch", "a..b", "a~1", "x:y", "", "   ", "end.lock",
    ])
    func refusesBadBranchNames(name: String) async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed()
        await #expect(throws: GitFailure.self) { try await repository.createBranch(name) }
        #expect(try await repository.snapshot().branch == "main")
    }

    @Test func refusesRevisionsThatAreOptions() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed()
        let output = sandbox.folder.appending(path: "written")
        let option = "--output=\(output.path)"
        await #expect(throws: GitFailure.self) { _ = try await repository.diff(from: option) }
        await #expect(throws: GitFailure.self) { _ = try await repository.log(limit: 1, revision: option) }
        await #expect(throws: GitFailure.self) { _ = try await repository.patch(ofCommit: option) }
        await #expect(throws: GitFailure.self) { _ = try await repository.merge(option) }
        await #expect(throws: GitFailure.self) { try await repository.restore("main.scad", from: option) }
        #expect(!FileManager.default.fileExists(atPath: output.path))
    }

    // MARK: Branches

    @Test(arguments: GitSandbox.Git.allCases)
    func createsSwitchesRenamesAndDeletesBranches(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        let repository = try await sandbox.committed()
        try await repository.createBranch("  new   lid\tidea ")
        #expect(try await repository.snapshot().branch == "new-lid-idea")
        try sandbox.write("idea\n", to: "main.scad")
        try await repository.commit("Idea")
        try await repository.switchBranch(main)
        #expect(sandbox.read("main.scad") == "cube(10);\n")
        try await repository.renameBranch("new-lid-idea", to: "lid two")
        #expect(try await repository.snapshot().localBranches.map(\.name) == ["lid-two", "main"])
        // Its commit is nowhere else, so it takes force.
        await #expect(throws: GitFailure.self) { try await repository.deleteBranch("lid-two") }
        try await repository.deleteBranch("lid-two", force: true)
        #expect(try await repository.snapshot().localBranches.map(\.name) == ["main"])
    }

    @Test func neverRenamesOrDeletesMain() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed()
        try await repository.createBranch("other")
        await #expect(throws: GitFailure.self) { try await repository.renameBranch("main", to: "trunk") }
        await #expect(throws: GitFailure.self) { try await repository.deleteBranch("main") }
        await #expect(throws: GitFailure.self) { try await repository.deleteBranch("main", force: true) }
        await #expect(throws: GitFailure.self) { try await repository.renameBranch("other", to: "main") }
        #expect(try await repository.snapshot().localBranches.map(\.name) == ["main", "other"])
    }

    @Test func doesNotOverwriteUncommittedWorkWhenSwitching() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.diverged()
        try sandbox.write("precious\n", to: "main.scad")
        await #expect(throws: GitFailure.self) {
            try await repository.switchBranch(.init(name: "idea", isRemote: false))
        }
        #expect(sandbox.read("main.scad") == "precious\n")
    }

    // MARK: Merging and conflicts

    @Test(arguments: GitSandbox.Git.allCases)
    func mergesCleanlyAndSaysWhenThereIsNothingToDo(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        let repository = try await sandbox.committed()
        try await repository.createBranch("idea")
        try sandbox.write("new\n", to: "part.scad")
        try await repository.commit("Part")
        try await repository.switchBranch(main)
        #expect(try await repository.merge("idea") == .merged)
        #expect(sandbox.exists("part.scad"))
        #expect(try await repository.merge("idea") == .upToDate)
    }

    /// Settings that would make a merge or pull behave otherwise.
    @Test func mergesDivergedBranchesWhateverTheUsersConfigPrefers() async throws {
        let sandbox = try GitSandbox()
        try sandbox.write(
            "[user]\n\tname = Test Person\n\temail = test@example.com\n"
                + "[merge]\n\tff = only\n[pull]\n\tff = only\n[diff]\n\tnoprefix = true\n",
            to: "gitconfig",
            in: sandbox.folder
        )
        let repository = try await sandbox.committed()
        try await repository.createBranch("idea")
        try sandbox.write("a\n", to: "a.scad")
        try await repository.commit("A")
        try await repository.switchBranch(main)
        try sandbox.write("b\n", to: "b.scad")
        try await repository.commit("B")
        #expect(try await repository.merge("idea") == .merged)
        #expect(try await repository.patch(ofCommit: "HEAD").files.map(\.path) == ["a.scad"])
    }

    @Test(arguments: GitSandbox.Git.allCases)
    func reportsConflictsAndCanBeAborted(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        let repository = try await sandbox.diverged()
        #expect(try await repository.merge("idea") == .conflicts(["main.scad"]))
        let snapshot = try await repository.snapshot()
        #expect(snapshot.operation == .merge(source: "idea"))
        #expect(snapshot.conflicts.map(\.path) == ["main.scad"])
        let conflict = GitConflictText(try #require(sandbox.read("main.scad")))
        #expect(conflict.blocks == [.init(ours: ["cube(20);"], theirs: ["cube(30);"])])
        await #expect(throws: GitFailure.self) { try await repository.commit("too soon") }
        await #expect(throws: GitFailure.self) { try await repository.commitStaged("too soon") }
        try await repository.abortMerge()
        #expect(sandbox.read("main.scad") == "cube(20);\n")
        #expect(try await repository.snapshot().operation == nil)
    }

    @Test(arguments: [
        (GitRepository.Resolution.ours, "cube(20);\n"), (.theirs, "cube(30);\n"),
    ])
    func settlesAConflictWithOneSide(resolution: GitRepository.Resolution, expected: String) async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.diverged()
        _ = try await repository.merge("idea")
        try await repository.resolve("main.scad", resolution)
        #expect(sandbox.read("main.scad") == expected)
        #expect(try await repository.snapshot().conflicts.isEmpty)
        try await repository.commit("Merged")
        let snapshot = try await repository.snapshot()
        #expect(snapshot.operation == nil)
        #expect(snapshot.commits.first?.parents.count == 2)
    }

    @Test(arguments: ["\n", "\r\n"])
    func refusesToCallMarkersResolved(ending: String) async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.diverged(
            ours: "a\(ending)cube(20);\(ending)",
            theirs: "a\(ending)cube(30);\(ending)"
        )
        _ = try await repository.merge("idea")
        await #expect(throws: GitFailure.self) { try await repository.resolve("main.scad", .resolved) }
        #expect(try await repository.snapshot().conflicts.count == 1)
        try sandbox.write("cube(25);\(ending)", to: "main.scad")
        try await repository.resolve("main.scad", .resolved)
        #expect(try await repository.snapshot().conflicts.isEmpty)
    }

    @Test func settlesAConflictWithTextOfItsOwn() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.diverged()
        _ = try await repository.merge("idea")
        let conflict = GitConflictText(try #require(sandbox.read("main.scad")))
        try await repository.resolve("main.scad", text: conflict.resolved([0: .both]))
        #expect(sandbox.read("main.scad") == "cube(20);\ncube(30);\n")
        try await repository.commit("Both")
        #expect(try await repository.snapshot().changes.isEmpty)
    }

    /// Committed from the panel, a settled merge takes everything, staged or not.
    @Test func commitStagedFinishesAMergeWhole() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.diverged()
        _ = try await repository.merge("idea")
        try await repository.resolve("main.scad", .theirs)
        try sandbox.write("extra\n", to: "extra.scad")
        try await repository.commitStaged("Merge idea")
        let snapshot = try await repository.snapshot()
        #expect(snapshot.changes.isEmpty)
        #expect(snapshot.commits.first?.parents.count == 2)
    }

    @Test(arguments: [true, false])
    func settlesAFileOneSideDeleted(oursDeleted: Bool) async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed()
        let file = sandbox.project.appending(path: "main.scad")
        try await repository.createBranch("idea")
        if oursDeleted {
            try sandbox.write("theirs\n", to: "main.scad")
        } else {
            try FileManager.default.removeItem(at: file)
        }
        try await repository.commit("Theirs")
        try await repository.switchBranch(main)
        if oursDeleted {
            try FileManager.default.removeItem(at: file)
        } else {
            try sandbox.write("ours\n", to: "main.scad")
        }
        try await repository.commit("Ours")
        #expect(try await repository.merge("idea") == .conflicts(["main.scad"]))
        let change = try #require(try await repository.snapshot().conflicts.first)
        #expect(change.isMissingInOurs == oursDeleted)
        #expect(change.isMissingInTheirs != oursDeleted)
        // Taking the side that deleted it deletes it.
        try await repository.resolve("main.scad", oursDeleted ? .ours : .theirs)
        #expect(!sandbox.exists("main.scad"))
        #expect(try await repository.snapshot().conflicts.isEmpty)
    }

    @Test func reverts() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed()
        try sandbox.write("two\n", to: "main.scad")
        try await repository.commit("Two")
        try await repository.revert("HEAD")
        #expect(sandbox.read("main.scad") == "cube(10);\n")
        #expect(try await repository.snapshot().commits.count == 3)
    }

    @Test func leavesNothingHalfDoneWhenARevertConflicts() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed()
        try sandbox.write("two\n", to: "main.scad")
        try await repository.commit("Two")
        try sandbox.write("three\n", to: "main.scad")
        try await repository.commit("Three")
        await #expect(throws: GitFailure.self) { try await repository.revert("HEAD~1") }
        let snapshot = try await repository.snapshot()
        #expect(snapshot.operation == nil)
        #expect(snapshot.changes.isEmpty)
        #expect(sandbox.read("main.scad") == "three\n")
    }

    // MARK: Reading

    @Test(arguments: GitSandbox.Git.allCases)
    func patchesEveryKindOfUncommittedChange(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        let repository = try await sandbox.committed(["a.scad": "one\n", "gone.scad": "g\n"])
        try sandbox.write("two\n", to: "a.scad")
        try FileManager.default.removeItem(at: sandbox.project.appending(path: "gone.scad"))
        try sandbox.write("n\n", to: "new.scad")
        try sandbox.write("", to: "empty.scad")
        let patch = try await repository.patch(of: try await repository.snapshot().changes)
        #expect(patch.files.map(\.path) == ["a.scad", "empty.scad", "gone.scad", "new.scad"])
        #expect(patch.files.map(\.isNew) == [false, true, false, true])
        #expect(patch.files[0].added == 1)
        #expect(patch.files[0].removed == 1)
        #expect(patch.files[2].isDeleted)
    }

    @Test func patchesBeforeTheFirstCommit() async throws {
        let sandbox = try GitSandbox()
        let repository = sandbox.repository
        try await repository.initialize()
        try sandbox.write("a\n", to: "a.scad")
        try await repository.stage(["a.scad"])
        let patch = try await repository.patch(of: try await repository.snapshot().changes)
        #expect(patch.files.map(\.path) == [".gitignore", "a.scad"])
        #expect(patch.files.map(\.isNew) == [true, true])
    }

    @Test func patchesTheFirstCommitAndGivesWholeMessages() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed()
        #expect(
            try await repository.patch(ofCommit: "HEAD").files.map(\.path) == [".gitignore", "main.scad"]
        )
        try sandbox.write("two\n", to: "main.scad")
        try await repository.commit("Subject\n\nA longer explanation.")
        #expect(try await repository.message(of: "HEAD") == "Subject\n\nA longer explanation.")
    }

    @Test func graphsEveryBranchWithItsRefs() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.diverged()
        let rows = try await repository.snapshot().graph.rows
        #expect(rows.count == 3)
        #expect(rows.first { $0.commit.subject == "Ours" }?.commit.refs == ["HEAD -> refs/heads/main"])
        #expect(rows.first { $0.commit.subject == "Ours" }?.column == 0)
        #expect(rows.first { $0.commit.subject == "Theirs" }?.column == 1)
    }

    @Test(arguments: GitSandbox.Git.allCases)
    func writesOutACommitWithoutTouchingTheRepository(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        let repository = try await sandbox.committed(["parts/a.scad": "one\n"])
        try sandbox.write("two\n", to: "parts/a.scad")
        try sandbox.write("staged\n", to: "b.scad")
        try await repository.stage(["b.scad"])
        let before = try await repository.snapshot()
        var copy: GitTreeCopy? = try GitTreeCopy()
        try await repository.export("HEAD", to: try #require(copy))
        let root = try #require(copy?.root)
        #expect(sandbox.read("parts/a.scad", in: root) == "one\n")
        #expect(sandbox.read("b.scad", in: root) == nil)
        #expect(try await repository.snapshot() == before)
        let scratch = try #require(copy?.scratch)
        copy = nil
        #expect(!FileManager.default.fileExists(atPath: scratch.path))
    }
}
