import Foundation
import Testing

@testable import Scadifier

/// What the Model picker of a comparison groups files by.
@Suite(.quick(.seconds(5)))
struct GitModelChangeTests {
    private func project(_ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "change-\(UUID().uuidString)")
        for (path, text) in files {
            let url = root.appending(path: path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data(text.utf8).write(to: url)
        }
        return root
    }

    @Test func namesTheFourGroupsInOrder() {
        #expect(GitModelChange(code: true, geometry: true) == .geometryAndCode)
        #expect(GitModelChange(code: false, geometry: true) == .geometry)
        #expect(GitModelChange(code: true, geometry: false) == .code)
        #expect(GitModelChange(code: false, geometry: false) == .unchanged)
        #expect(GitModelChange.allCases == [.geometryAndCode, .geometry, .code, .unchanged])
    }

    /// A file can build differently without a word of it changing.
    @Test func followsWhatAFileReadsHoweverIndirectly() throws {
        let files = [
            "main.scad": "use <parts/lid.scad>\nlid();",
            "parts/lid.scad": "include <../config.scad>\nmodule lid() import(\"../mesh.stl\");",
            "config.scad": "w = 1;",
            "mesh.stl": "one",
            "alone.scad": "cube();",
        ]
        let before = try project(files)
        for changed in ["config.scad", "mesh.stl"] {
            let after = try project(files.merging([changed: "changed"]) { $1 })
            let main = GitModelChange.read("main.scad", before: before, after: after)
            #expect(!main.code, "\(changed)")
            #expect(main.inputs, "\(changed)")
            let alone = GitModelChange.read("alone.scad", before: before, after: after)
            #expect(!alone.inputs, "\(changed)")
        }
        let same = GitModelChange.read("main.scad", before: before, after: before)
        #expect(!same.code)
        #expect(!same.inputs)
    }

    @Test func comparesARenamedFileWithWhatItWas() throws {
        let before = try project(["old.scad": "cube();"])
        let after = try project(["new.scad": "cube();"])
        #expect(!GitModelChange.read("new.scad", original: "old.scad", before: before, after: after).code)
        #expect(GitModelChange.read("new.scad", before: before, after: after).code)
        #expect(GitModelChange.read("new.scad", before: nil, after: after).code)
    }

    @Test func changesItsFingerprintWithItsInputs() throws {
        let before = try project(["a.scad": "include <b.scad>", "b.scad": "1"])
        let first = try project(["a.scad": "include <b.scad>", "b.scad": "2"])
        let second = try project(["a.scad": "include <b.scad>", "b.scad": "3"])
        func print(_ after: URL) -> Int {
            GitModelChange.read("a.scad", before: before, after: after).fingerprint
        }
        #expect(print(first) == print(first))
        #expect(print(first) != print(second))
    }

    @Test func copesWithFilesReadingEachOther() throws {
        let root = try project(["a.scad": "include <b.scad>", "b.scad": "include <a.scad>"])
        #expect(!GitModelChange.read("a.scad", before: root, after: root).inputs)
    }
}

/// The picker's groups as a window builds them, with the real compiler and a real
/// repository.
@Suite(.quick(.seconds(60)))
struct GitComparisonModelTests {
    @Test func groupsTheFilesOfAnUncommittedChange() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed([
            "main.scad": "include <size.scad>\ncube(s);",
            "size.scad": "s = 5;",
            "note.scad": "cube(2);",
            "same.scad": "sphere(1);",
        ])
        try sandbox.write("s = 8;", to: "size.scad")
        try sandbox.write("// a comment\ncube(2);", to: "note.scad")
        let model = GitComparisonModel()
        try await load(model, changed: ["note.scad", "size.scad"], from: repository)
        #expect(model.changes["main.scad"] == .geometry)
        #expect(model.changes["note.scad"] == .code)
        // Only a variable, so nothing of its own to build.
        #expect(model.changes["size.scad"] == .code)
        #expect(model.changes["same.scad"] == .unchanged)
        #expect(model.groups.map(\.change) == [.geometry, .code, .unchanged])
        #expect(model.groups[0].files == ["main.scad"])
        // The part with a model to look at is the one put up.
        #expect(model.hasGeometryChange)
        #expect(model.entry == "main.scad")
    }

    @Test func hasNoModelToShowForAChangeOfCodeAlone() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed(["main.scad": "cube(2);", "other.scad": "cube(1);"])
        try sandbox.write("// tidied\ncolor(\"red\") cube(2);", to: "main.scad")
        let model = GitComparisonModel()
        try await load(model, changed: ["main.scad"], from: repository)
        #expect(!model.hasGeometryChange)
        #expect(model.entry == nil)
        #expect(model.changes["main.scad"] == .code)
    }

    /// Asked about one file, another's new shape is no reason to show models.
    @Test func goesByTheOneFileAskedAbout() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed(["a.scad": "cube(1);", "b.scad": "cube(1);"])
        try sandbox.write("cube(1); // note", to: "a.scad")
        try sandbox.write("cube(2);", to: "b.scad")
        let code = GitComparisonModel()
        try await load(code, changed: ["a.scad"], path: "a.scad", from: repository)
        #expect(!code.hasGeometryChange)
        let solid = GitComparisonModel()
        try await load(solid, changed: ["b.scad"], path: "b.scad", from: repository)
        #expect(solid.hasGeometryChange)
        #expect(solid.entry == "b.scad")
    }

    private func load(
        _ model: GitComparisonModel,
        changed: [String],
        path: String? = nil,
        from repository: GitRepository
    ) async throws {
        let head = try #require(try await repository.log(limit: 1).first?.hash)
        await model.load(.init(before: head, changed: changed, path: path), from: repository)
        // Bounded, so a failure is reported and does not run into the time limit.
        for _ in 0..<400 where !model.isSorted {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(model.isSorted)
    }
}
