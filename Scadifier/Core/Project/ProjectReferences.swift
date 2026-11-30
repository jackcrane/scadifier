import Foundation

/// Which files of a project read which, and what a move does to that. Paths are
/// absolute, and compared as the usual Mac disk does, without regard to capitals.
nonisolated enum ProjectReferences {
    /// A file or folder going from one path to another.
    struct Move: Equatable {
        var from: String
        var to: String

        /// Where `path` is afterwards.
        func apply(to path: String) -> String {
            guard ProjectReferences.covers(from, path) else { return path }
            return to + (path as NSString).substring(from: (from as NSString).length)
        }
    }

    /// Whether `path` is `container`, or is somewhere inside it.
    static func covers(_ container: String, _ path: String) -> Bool {
        let container = container.lowercased()
        let path = path.lowercased()
        return path == container || path.hasPrefix(container + "/")
    }

    /// The file that `reference`, written in the file at `file`, names.
    static func target(of reference: String, in file: String) -> String {
        let folder = (file as NSString).deletingLastPathComponent
        let path =
            reference.hasPrefix("/") ? reference : (folder as NSString).appendingPathComponent(reference)
        var parts: [Substring] = []
        for part in path.split(separator: "/") where part != "." {
            if part == ".." { _ = parts.popLast() } else { parts.append(part) }
        }
        return "/" + parts.joined(separator: "/")
    }

    /// How a file in `folder` writes the path of `target`.
    static func relativePath(to target: String, from folder: String) -> String {
        let there = target.split(separator: "/")
        let here = folder.split(separator: "/")
        var shared = 0
        while shared < here.count, shared < there.count - 1,
            here[shared].lowercased() == there[shared].lowercased()
        {
            shared += 1
        }
        let up = Array(repeating: "..", count: here.count - shared)
        return (up + there[shared...].map(String.init)).joined(separator: "/")
    }

    /// The paths of the files, among those outside `removed`, that include or use
    /// something in it.
    static func dependents(on removed: String, in sources: [(path: String, text: String)]) -> [String] {
        var found: [String] = []
        for source in sources where !covers(removed, source.path) && !found.contains(source.path) {
            let reads = SourceReferences.references(in: source.text).contains {
                covers(removed, target(of: $0.path, in: source.path))
            }
            if reads { found.append(source.path) }
        }
        return found
    }

    /// The text of the file that was at `file`, with its references still naming
    /// the same files after `move`; `nil` if none has to change.
    /// - Parameter exists: whether a file was there before the move. A reference to
    ///   nothing, as to a library, is left as written.
    static func updating(
        _ text: String,
        at file: String,
        for move: Move,
        exists: (String) -> Bool
    ) -> String? {
        let result = NSMutableString(string: text)
        let moved = move.apply(to: file)
        var isChanged = false
        // From the end, so that the ranges before stay good.
        for reference in SourceReferences.references(in: text).reversed() {
            let old = target(of: reference.path, in: file)
            guard exists(old) else { continue }
            let new = move.apply(to: old)
            // Capitals count here: a rename may change nothing else.
            if target(of: reference.path, in: moved) == new { continue }
            let written =
                reference.path.hasPrefix("/")
                ? new : relativePath(to: new, from: (moved as NSString).deletingLastPathComponent)
            guard written != reference.path else { continue }
            result.replaceCharacters(in: reference.range, with: written)
            isChanged = true
        }
        return isChanged ? result as String : nil
    }
}
