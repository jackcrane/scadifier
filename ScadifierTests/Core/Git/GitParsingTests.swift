import Foundation
import Testing

@testable import Scadifier

@Suite(.quick)
struct GitParsingTests {
    private func status(_ entries: [String]) -> GitSnapshot {
        var snapshot = GitSnapshot()
        snapshot.read(status: entries.joined(separator: "\0") + "\0")
        return snapshot
    }

    @Test func readsBranchAndDistanceFromUpstream() {
        let snapshot = status([
            "# branch.oid abc", "# branch.head lid", "# branch.upstream remote/lid", "# branch.ab +2 -3",
        ])
        #expect(snapshot.branch == "lid")
        #expect(snapshot.upstream == "remote/lid")
        #expect(snapshot.ahead == 2)
        #expect(snapshot.behind == 3)
        #expect(status(["# branch.head (detached)"]).branch == nil)
    }

    @Test func separatesWhatIsStagedFromWhatIsNot() throws {
        let hashes = "N... 100644 100644 100644 1111 2222"
        let snapshot = status([
            "1 M. \(hashes) staged.scad",
            "1 .M \(hashes) unstaged.scad",
            "1 MM \(hashes) both.scad",
            "1 A. \(hashes) added.scad",
            "1 .D \(hashes) gone.scad",
            "? new file.scad",
        ])
        func change(_ path: String) throws -> GitSnapshot.Change {
            try #require(snapshot.changes.first { $0.path == path })
        }
        #expect(try change("staged.scad").staged == .modified)
        #expect(try change("staged.scad").unstaged == nil)
        #expect(try change("unstaged.scad").staged == nil)
        #expect(try change("unstaged.scad").unstaged == .modified)
        #expect(try change("both.scad").staged == .modified)
        #expect(try change("both.scad").unstaged == .modified)
        #expect(try change("added.scad").kind == .added)
        #expect(try change("gone.scad").kind == .deleted)
        #expect(try change("new file.scad").kind == .untracked)
        #expect(snapshot.stagedChanges.map(\.path) == ["added.scad", "both.scad", "staged.scad"])
        #expect(snapshot.unstagedChanges.count == 4)
    }

    @Test func keepsSpacesInRenamedAndConflictedPaths() throws {
        let snapshot = status([
            "2 R. N... 100644 100644 100644 1111 2222 R100 parts/new name.scad", "parts/old name.scad",
            "u UD N... 100644 100644 000000 100644 1111 2222 3333 my lid.scad",
        ])
        let renamed = try #require(snapshot.changes.first { $0.kind == .renamed })
        #expect(renamed.path == "parts/new name.scad")
        #expect(renamed.original == "parts/old name.scad")
        let conflict = try #require(snapshot.conflicts.first)
        #expect(conflict.path == "my lid.scad")
        #expect(conflict.isMissingInTheirs)
        #expect(!conflict.isMissingInOurs)
        // A conflict is neither staged nor unstaged: it has a list of its own.
        #expect(!snapshot.unstagedChanges.contains(conflict))
    }

    @Test func readsCommitsBranchesAndRemotes() throws {
        let log =
            "abc123\u{1f}abc\u{1f}A Person\u{1f}1700000000\u{1f}p1 p2\u{1f}"
            + "HEAD -> refs/heads/main, tag: refs/tags/v1\u{1f}Merge, with: punctuation\u{1e}\n"
        let commit = try #require(GitSnapshot.commits(from: log).first)
        #expect(commit.parents == ["p1", "p2"])
        #expect(commit.refs == ["HEAD -> refs/heads/main", "tag: refs/tags/v1"])
        #expect(commit.subject == "Merge, with: punctuation")
        #expect(commit.date == Date(timeIntervalSince1970: 1_700_000_000))

        let branches = GitSnapshot.branches(
            from: "refs/heads/main\u{1f}remote/main\nrefs/remotes/remote/HEAD\u{1f}\n"
                + "refs/remotes/remote/lid\u{1f}\n"
        )
        #expect(branches.map(\.name) == ["main", "remote/lid"])
        #expect(branches.map(\.isRemote) == [false, true])
        #expect(branches[0].upstream == "remote/main")

        let remotes = GitSnapshot.remotes(
            from: "origin\thttps://example.com/a b.git (fetch)\norigin\thttps://example.com/a b.git (push)\n"
        )
        #expect(remotes == [.init(name: "origin", url: "https://example.com/a b.git")])
    }

    @Test func prefersTheRemoteItNamedThenOrigin() {
        var snapshot = GitSnapshot()
        #expect(snapshot.remote == nil)
        snapshot.remotes = [.init(name: "upstream", url: "u")]
        #expect(snapshot.remote?.name == "upstream")
        snapshot.remotes.append(.init(name: "origin", url: "o"))
        #expect(snapshot.remote?.name == "origin")
        snapshot.remotes.append(.init(name: "remote", url: "r"))
        #expect(snapshot.remote?.name == "remote")
    }

    @Test func keepsLoginsByServerAndNoFurther() {
        #expect(GitSettings.server(of: "https://GitHub.com/me/part.git") == "https://github.com")
        #expect(GitSettings.server(of: "http://127.0.0.1:8080/x") == "http://127.0.0.1:8080")
        #expect(GitSettings.server(of: "git@github.com:me/part.git") == nil)
        #expect(GitSettings.server(of: "ssh://git@github.com/me/part.git") == nil)
        #expect(GitSettings.server(of: "/tmp/part.git") == nil)

        let suite = "GitSettingsTests-\(UUID().uuidString)"
        let settings = GitSettings(defaults: UserDefaults(suiteName: suite)!)
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        #expect(settings.identity == nil)
        settings.identity = .init(name: "Only a name", email: "")
        #expect(settings.identity == nil)
        settings.set(.init(username: "me", token: "t"), for: "https://github.com")
        #expect(settings.credential(for: "https://github.com")?.token == "t")
        #expect(settings.credential(for: "https://example.com") == nil)
        settings.set(nil, for: "https://github.com")
        #expect(settings.servers.isEmpty)
    }

    @Test func marksChangedFilesAndTheFoldersHoldingThem() {
        var snapshot = GitSnapshot()
        snapshot.changes = [
            .init(path: "parts/deep/peg.scad", kind: .untracked),
            .init(path: "parts/lid.scad", kind: .conflicted),
            .init(path: "main.scad", kind: .modified),
        ]
        let marks = GitStatusMarks(root: "/p", snapshot: snapshot)
        #expect(marks["/p/main.scad"] == .modified)
        #expect(marks["/p/parts/deep/peg.scad"] == .untracked)
        #expect(marks["/p/parts/deep"] == .modified)
        // A conflict outranks the rest, whatever order they come in.
        #expect(marks["/p/parts"] == .conflicted)
        #expect(marks["/p/other.scad"] == nil)
        #expect(marks[nil] == nil)
    }
}
