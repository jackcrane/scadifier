import Foundation

/// A repository as it stood when it was last read.
nonisolated struct GitSnapshot: Sendable, Equatable {
    struct Change: Sendable, Equatable, Identifiable {
        enum Kind: String, Sendable {
            case modified, added, deleted, renamed, untracked, conflicted
        }

        var path: String
        var kind: Kind
        /// How the index differs from the last commit, if it does.
        var staged: Kind?
        /// How the file differs from the index, if it does.
        var unstaged: Kind?
        /// Where a renamed file was.
        var original: String?
        /// For a conflict, the two letters saying what each side did.
        var code = ""

        var id: String { path }
        /// A side of a conflict that no longer has the file.
        var isMissingInOurs: Bool { ["DD", "DU", "UA"].contains(code) }
        var isMissingInTheirs: Bool { ["DD", "UD", "AU"].contains(code) }
    }

    struct Branch: Sendable, Equatable, Identifiable {
        var name: String
        var isRemote: Bool
        var upstream: String?

        var id: String { (isRemote ? "remote/" : "") + name }
    }

    struct Commit: Sendable, Equatable, Identifiable {
        var hash: String
        var short: String
        var author: String
        var date: Date
        var subject: String
        var parents: [String] = []
        /// What points at it, as `HEAD -> refs/heads/main` or `tag: refs/tags/v1`.
        var refs: [String] = []

        var id: String { hash }
    }

    struct Remote: Sendable, Equatable, Identifiable {
        var name: String
        var url: String

        var id: String { name }
    }

    /// Something left half done.
    enum Operation: Sendable, Equatable {
        /// `source` is what is being merged in, as git's message names it.
        case merge(source: String)
        /// A rebase or the like, started outside the app.
        case other(String)
    }

    /// `nil` when HEAD is detached.
    var branch: String?
    var upstream: String?
    var ahead = 0
    var behind = 0
    var changes: [Change] = []
    var branches: [Branch] = []
    /// The current branch's history.
    var commits: [Commit] = []
    /// The history of every branch and tag, for drawing.
    var graph = GitGraph()
    var remotes: [Remote] = []
    var operation: Operation?

    var conflicts: [Change] { changes.filter { $0.kind == .conflicted } }
    var stagedChanges: [Change] { changes.filter { $0.staged != nil } }
    var unstagedChanges: [Change] { changes.filter { $0.unstaged != nil } }
    var localBranches: [Branch] { branches.filter { !$0.isRemote } }
    var remoteBranches: [Branch] { branches.filter(\.isRemote) }
    /// The one remote the app works with. One it added is named `remote`; a
    /// repository from elsewhere may call its own something else.
    var remote: Remote? {
        remotes.first { $0.name == GitRepository.remoteName }
            ?? remotes.first { $0.name == "origin" } ?? remotes.first
    }

    /// What one letter of a status says.
    private static func kind(of letter: Character) -> Change.Kind? {
        switch letter {
        case "M", "T": .modified
        case "A", "C": .added
        case "D": .deleted
        case "R": .renamed
        default: nil
        }
    }

    // MARK: Parsing

    /// Reads `git status --porcelain=v2 --branch -z`.
    mutating func read(status: String) {
        var entries = status.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)[...]
        while let entry = entries.popFirst() {
            // The path is whatever follows the fixed fields, spaces and all.
            func field(_ count: Int) -> [String] {
                entry.split(separator: " ", maxSplits: count, omittingEmptySubsequences: false).map(
                    String.init
                )
            }
            switch entry.first {
            case "#":
                let parts = field(3)
                guard parts.count >= 3 else { break }
                switch parts[1] {
                case "branch.head": branch = parts[2] == "(detached)" ? nil : parts[2]
                case "branch.upstream": upstream = parts[2]
                case "branch.ab" where parts.count == 4:
                    ahead = abs(Int(parts[2]) ?? 0)
                    behind = abs(Int(parts[3]) ?? 0)
                default: break
                }
            case "1":
                let parts = field(8)
                guard parts.count == 9, let index = parts[1].first, let tree = parts[1].last else { break }
                let code = parts[1]
                let kind: Change.Kind =
                    code.contains("D") ? .deleted : code.hasPrefix("A") ? .added : .modified
                changes.append(
                    Change(
                        path: parts[8],
                        kind: kind,
                        staged: Self.kind(of: index),
                        unstaged: Self.kind(of: tree)
                    )
                )
            case "2":
                let parts = field(9)
                guard parts.count == 10, let index = parts[1].first, let tree = parts[1].last else { break }
                changes.append(
                    Change(
                        path: parts[9],
                        kind: .renamed,
                        staged: Self.kind(of: index),
                        unstaged: Self.kind(of: tree),
                        original: entries.popFirst()
                    )
                )
            case "u":
                let parts = field(10)
                guard parts.count == 11 else { break }
                changes.append(Change(path: parts[10], kind: .conflicted, code: parts[1]))
            case "?":
                changes.append(
                    Change(path: String(entry.dropFirst(2)), kind: .untracked, unstaged: .untracked)
                )
            default: break
            }
        }
        changes.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    static let logFormat = "%H%x1f%h%x1f%an%x1f%at%x1f%P%x1f%D%x1f%s%x1e"

    static func commits(from log: String) -> [Commit] {
        log.split(separator: "\u{1e}").compactMap { record in
            let parts = record.trimmingCharacters(in: .newlines)
                .split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 7, let time = TimeInterval(parts[3]) else { return nil }
            return Commit(
                hash: parts[0],
                short: parts[1],
                author: parts[2],
                date: Date(timeIntervalSince1970: time),
                subject: parts[6],
                parents: parts[4].split(separator: " ").map(String.init),
                refs: parts[5].isEmpty ? [] : parts[5].components(separatedBy: ", ")
            )
        }
    }

    static let branchFormat = "%(refname)%1f%(upstream:short)"

    static func branches(from refs: String) -> [Branch] {
        refs.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
            guard let ref = parts.first else { return nil }
            let upstream = parts.count > 1 && !parts[1].isEmpty ? parts[1] : nil
            if ref.hasPrefix("refs/heads/") {
                return Branch(name: String(ref.dropFirst(11)), isRemote: false, upstream: upstream)
            }
            // A remote's HEAD only points at one of its branches.
            guard ref.hasPrefix("refs/remotes/"), !ref.hasSuffix("/HEAD") else { return nil }
            return Branch(name: String(ref.dropFirst(13)), isRemote: true)
        }
    }

    /// Reads `git remote -v`.
    static func remotes(from list: String) -> [Remote] {
        list.split(separator: "\n").compactMap { line in
            guard line.hasSuffix(" (fetch)") else { return nil }
            let parts = line.dropLast(8).split(separator: "\t", maxSplits: 1).map(String.init)
            return parts.count == 2 ? Remote(name: parts[0], url: parts[1]) : nil
        }
    }
}
