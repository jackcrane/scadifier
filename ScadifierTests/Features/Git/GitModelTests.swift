import Foundation
import Testing

@testable import Scadifier

@Suite(.quick(.seconds(30)))
struct GitModelTests {
    @Test func goesFromNoRepositoryToReady() async throws {
        let sandbox = try GitSandbox()
        let model = GitModel(repository: sandbox.repository)
        #expect(model.state == .loading)
        await model.refresh()
        #expect(model.state == .noRepository)
        try await model.perform { try await $0.initialize() }
        #expect(model.snapshot?.branch == "main")
        #expect(!model.isBusy)
    }

    /// Diffs are read again after any reading, since files may differ with the same
    /// status.
    @Test func countsEveryReading() async throws {
        let sandbox = try GitSandbox()
        _ = try await sandbox.committed()
        let model = GitModel(repository: sandbox.repository)
        await model.refresh()
        let first = model.generation
        await model.refresh()
        #expect(model.generation == first + 1)
    }

    /// Two writes at once would fight over git's lock.
    @Test func doesOneThingAtATime() async throws {
        let sandbox = try GitSandbox()
        _ = try await sandbox.committed()
        let model = GitModel(repository: sandbox.repository)
        for number in 0..<8 {
            try sandbox.write("\(number)\n", to: "f\(number).scad")
        }
        try await withThrowingTaskGroup { group in
            for number in 0..<8 {
                group.addTask {
                    try await model.perform {
                        try await $0.stage(["f\(number).scad"])
                        try await $0.commitStaged("\(number)")
                    }
                }
            }
            try await group.waitForAll()
        }
        #expect(model.snapshot?.commits.count == 9)
        #expect(model.snapshot?.changes.isEmpty == true)
        #expect(!model.isBusy)
    }

    @Test func carriesOnAfterAFailure() async throws {
        let sandbox = try GitSandbox()
        _ = try await sandbox.committed()
        let model = GitModel(repository: sandbox.repository)
        await #expect(throws: GitFailure.self) {
            try await model.perform { try await $0.deleteBranch("no such branch") }
        }
        try await model.perform { try await $0.createBranch("next") }
        #expect(model.snapshot?.branch == "next")
        #expect(!model.isBusy)
    }

    @Test func offersAMergeMessageAndTakesItBack() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.diverged()
        let model = GitModel(repository: repository)
        _ = try await model.perform { try await $0.merge("idea") }
        #expect(model.message == "Merge idea")
        #expect(model.conflictFiles == ["main.scad"])
        model.drafts["main.scad"] = GitConflictDraft(text: "t")
        // A settled file stays listed until the merge is over.
        try await model.perform { try await $0.resolve("main.scad", .ours) }
        #expect(model.conflictFiles == ["main.scad"])
        try await model.perform { try await $0.abortMerge() }
        #expect(model.message.isEmpty)
        #expect(model.conflictFiles.isEmpty)
        #expect(model.drafts.isEmpty)
    }

    @Test func leavesATypedMessageAlone() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.diverged()
        let model = GitModel(repository: repository)
        model.message = "My words"
        _ = try await model.perform { try await $0.merge("idea") }
        #expect(model.message == "My words")
        try await model.perform { try await $0.abortMerge() }
        #expect(model.message == "My words")
    }
}
