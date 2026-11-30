/// Where each commit and the lines between them go when history is drawn as a
/// graph, a row to a commit.
///
/// Each branch has a column of its own, so one that is only ahead of another still
/// forks off it, where `git log --graph` would draw a straight line. `main` is
/// always the first column.
nonisolated struct GitGraph: Sendable, Equatable {
    /// Half a row's worth of line, from one column to another.
    struct Segment: Sendable, Equatable {
        var from: Int
        var to: Int
        var color: Int
    }

    struct Row: Sendable, Equatable, Identifiable {
        var commit: GitSnapshot.Commit
        /// The column of the commit's dot.
        var column: Int
        /// From the row's top edge to its middle.
        var top: [Segment] = []
        /// From its middle to its bottom edge.
        var bottom: [Segment] = []

        var id: String { commit.hash }
    }

    var rows: [Row] = []
    /// The most columns any row uses.
    var width = 0

    /// A line from a commit down to one of its parents, which leaves the child's
    /// column, runs down one column and ends at the parent's.
    private struct Edge {
        var child: Int
        /// Past the last row if the parent is not among those drawn.
        var parent: Int
        var childChain: Int
        /// `nil` for one that runs down a column of its own.
        var along: Int?
        var parentChain: Int?
    }

    /// Rows a column is taken for.
    private struct Span {
        var first: Int
        var last: Int
    }

    /// `commits` must have every parent after its children, as `--date-order` gives
    /// them.
    init(_ commits: [GitSnapshot.Commit] = []) {
        guard !commits.isEmpty else { return }
        let index = Dictionary(
            commits.enumerated().map { ($0.element.hash, $0.offset) }
        ) { first, _ in first }
        let chains = Self.chains(commits, index: index)
        let count = (chains.max() ?? 0) + 1

        var spans = [Span](repeating: Span(first: commits.count, last: 0), count: count)
        for (row, chain) in chains.enumerated() {
            spans[chain].first = min(spans[chain].first, row)
            spans[chain].last = max(spans[chain].last, row)
        }

        var edges: [Edge] = []
        for (row, commit) in commits.enumerated() {
            for (number, hash) in commit.parents.enumerated() {
                let chain = chains[row]
                let parent = index[hash] ?? commits.count
                let other = index[hash].map { chains[$0] }
                var edge = Edge(child: row, parent: parent, childChain: chain, parentChain: other)
                if number == 0 || other == chain {
                    // Down the child's own column, turning in at the parent.
                    edge.along = chain
                    spans[chain].last = max(spans[chain].last, min(parent, commits.count - 1))
                } else if let other, other != 0, spans[other].first == parent {
                    // A side line first met here: up its column to the merge.
                    edge.along = other
                    spans[other].first = row
                }
                edges.append(edge)
            }
        }

        // `main` first, then the others from the top, each in the first column free
        // for all its rows.
        var columns = [Int](repeating: 0, count: count)
        var taken: [[Span]] = [[Span(first: 0, last: commits.count)]]
        func place(_ span: Span) -> Int {
            let free = taken.indices.dropFirst().first { column in
                taken[column].allSatisfy { $0.last < span.first || $0.first > span.last }
            }
            if let free {
                taken[free].append(span)
                return free
            }
            taken.append([span])
            return taken.count - 1
        }
        for chain in spans.indices.dropFirst().sorted(by: { spans[$0].first < spans[$1].first }) {
            columns[chain] = place(spans[chain])
        }

        rows = commits.enumerated().map { Row(commit: $1, column: columns[chains[$0]]) }
        for edge in edges {
            let from = columns[edge.childChain]
            let to = edge.parentChain.map { columns[$0] }
            let along =
                edge.along.map { columns[$0] }
                // Merging in something with newer commits above it, as `main` into a
                // branch: its column is taken, so the line needs another.
                ?? place(Span(first: edge.child + 1, last: min(edge.parent, commits.count) - 1))
            rows[edge.child].bottom.append(Segment(from: from, to: along, color: along))
            for row in (edge.child + 1)..<max(edge.child + 1, min(edge.parent, commits.count)) {
                rows[row].top.append(Segment(from: along, to: along, color: along))
                rows[row].bottom.append(Segment(from: along, to: along, color: along))
            }
            if edge.parent < commits.count {
                rows[edge.parent].top.append(Segment(from: along, to: to ?? along, color: along))
            }
        }
        width = rows.reduce(0) { widest, row in
            let used = (row.top + row.bottom).flatMap { [$0.from, $0.to] } + [row.column]
            return max(widest, (used.max() ?? 0) + 1)
        }
    }

    /// Which line of work each row belongs to, 0 being `main`'s. A line follows
    /// first parents from its tip until it reaches one already spoken for.
    private static func chains(_ commits: [GitSnapshot.Commit], index: [String: Int]) -> [Int] {
        func names(_ commit: GitSnapshot.Commit) -> [String] {
            commit.refs.map { $0.hasPrefix("HEAD -> ") ? String($0.dropFirst(8)) : $0 }
        }
        let isBranch = { (commit: GitSnapshot.Commit) in
            names(commit).contains { $0.hasPrefix("refs/heads/") }
        }
        let main = "refs/heads/\(GitRepository.defaultBranch)"
        var chains = [Int?](repeating: nil, count: commits.count)
        var next = 0

        /// Claims from `start` down, stopping short of another branch's tip.
        func claim(_ start: Int, as chain: Int) {
            var row: Int? = start
            while let current = row, chains[current] == nil {
                if current != start, chain != 0, isBranch(commits[current]) { break }
                chains[current] = chain
                row = commits[current].parents.first.flatMap { index[$0] }
            }
        }

        // Without a `main`, the newest commit's line takes its place.
        claim(commits.firstIndex { names($0).contains(main) } ?? 0, as: 0)
        // Local branches before whatever else is left: remotes', tags and the sides
        // of merges whose branches are gone.
        for onlyBranches in [true, false] {
            for (row, commit) in commits.enumerated()
            where chains[row] == nil && (!onlyBranches || isBranch(commit)) {
                next += 1
                claim(row, as: next)
            }
        }
        return chains.map { $0 ?? 0 }
    }
}
