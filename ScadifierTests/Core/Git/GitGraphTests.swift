import Foundation
import Testing

@testable import Scadifier

@Suite(.quick(.seconds(2)))
struct GitGraphTests {
    private func commit(_ hash: String, _ parents: [String] = [], _ refs: [String] = []) -> GitSnapshot.Commit
    {
        .init(
            hash: hash,
            short: hash,
            author: "a",
            date: .now,
            subject: hash,
            parents: parents,
            refs: refs
        )
    }

    private func columns(_ graph: GitGraph) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: graph.rows.map { ($0.commit.hash, $0.column) })
    }

    /// What every drawing must satisfy, whatever the history.
    private func check(_ graph: GitGraph, _ commits: [GitSnapshot.Commit]) {
        #expect(graph.rows.map(\.commit.hash) == commits.map(\.hash))
        let rows = graph.rows
        // No line stops or starts between one row and the next.
        for (upper, lower) in zip(rows, rows.dropFirst()) {
            #expect(Set(upper.bottom.map(\.to)) == Set(lower.top.map(\.from)), "at \(lower.commit.hash)")
        }
        // Lines leave and reach dots, never thin air.
        for row in rows {
            #expect(row.column < graph.width)
            if !row.commit.parents.isEmpty {
                #expect(row.bottom.contains { $0.from == row.column }, "\(row.commit.hash) has no way down")
            }
        }
        let present = Set(commits.map(\.hash))
        for (index, row) in rows.enumerated() where index > 0 {
            let hasChild = commits[..<index].contains { $0.parents.contains(row.commit.hash) }
            if hasChild, present.contains(row.commit.hash) {
                #expect(row.top.contains { $0.to == row.column }, "nothing reaches \(row.commit.hash)")
            }
        }
    }

    @Test func drawsOneLineOfWorkStraight() {
        let commits = [
            commit("c", ["b"], ["HEAD -> refs/heads/main"]), commit("b", ["a"]), commit("a"),
        ]
        let graph = GitGraph(commits)
        check(graph, commits)
        #expect(graph.width == 1)
    }

    /// The case that looked wrong: a branch that is only ahead of `main`.
    @Test func forksABranchThatIsOnlyAhead() {
        let commits = [
            commit("new", ["tip"], ["HEAD -> refs/heads/idea"]),
            commit("tip", ["first"], ["refs/heads/main"]),
            commit("first"),
        ]
        let graph = GitGraph(commits)
        check(graph, commits)
        #expect(columns(graph) == ["new": 1, "tip": 0, "first": 0])
    }

    @Test func givesEachBranchItsOwnColumnWithMainFirst() {
        let commits = [
            commit("x2", ["x1"], ["refs/heads/x"]),
            commit("m", ["base"], ["refs/heads/main"]),
            commit("y", ["x1"], ["refs/heads/y"]),
            commit("x1", ["base"]),
            commit("base"),
        ]
        let graph = GitGraph(commits)
        check(graph, commits)
        let columns = columns(graph)
        #expect(columns["m"] == 0)
        #expect(columns["base"] == 0)
        #expect(Set([columns["x2"]!, columns["y"]!, 0]).count == 3)
    }

    @Test func drawsAMergedBranchComingBack() {
        let commits = [
            commit("merge", ["a", "side"], ["refs/heads/main"]),
            commit("side", ["base"]),
            commit("a", ["base"]),
            commit("base"),
        ]
        let graph = GitGraph(commits)
        check(graph, commits)
        #expect(graph.width == 2)
        #expect(graph.rows[0].bottom.count == 2)
    }

    /// Merging `main` into a branch must not run the line over the newer commits of
    /// `main`, which were not merged.
    @Test func keepsAMergeFromMainClearOfItsNewerCommits() {
        let commits = [
            commit("x", ["f", "shared"], ["refs/heads/idea"]),
            commit("newer", ["shared"], ["refs/heads/main"]),
            commit("f", ["base"]),
            commit("shared", ["base"]),
            commit("base"),
        ]
        let graph = GitGraph(commits)
        check(graph, commits)
        #expect(graph.width == 3)
    }

    @Test func copesWithNoMainAndWithHistoryCutShort() {
        #expect(GitGraph([]).rows.isEmpty)
        let commits = [commit("b", ["a"], ["refs/heads/dev"]), commit("a", ["not listed"])]
        let graph = GitGraph(commits)
        check(graph, commits)
        #expect(graph.width == 1)
    }

    /// Many shapes of history, the same ones every run.
    @Test(arguments: 0..<60)
    func holdsTogetherForAnyHistory(seed: Int) {
        var state = UInt64(seed) &* 2_654_435_761 &+ 1
        func random(_ limit: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1
            return Int((state >> 33) % UInt64(limit))
        }
        let count = 2 + random(14)
        // Row 0 is the newest; parents are always further down.
        let commits = (0..<count).map { index in
            var parents: Set<Int> = []
            if index < count - 1 {
                parents.insert(index + 1 + random(min(3, count - 1 - index)))
                if random(4) == 0 { parents.insert(index + 1 + random(count - 1 - index)) }
            }
            let refs = random(4) == 0 ? ["refs/heads/b\(index)"] : []
            return commit(
                "c\(index)",
                parents.sorted().map { "c\($0)" },
                index == seed % count ? ["refs/heads/main"] : refs
            )
        }
        check(GitGraph(commits), commits)
    }
}
