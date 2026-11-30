import Foundation

/// A unified diff, read into the files, hunks and lines a view can lay out.
nonisolated struct GitPatch: Sendable, Equatable {
    struct Line: Sendable, Equatable {
        enum Kind: Sendable, Equatable {
            case context, added, removed
        }

        var kind: Kind
        var text: String
        /// Its number in the old file, if it was there.
        var old: Int?
        /// Its number in the new file, if it is there.
        var new: Int?
    }

    struct Hunk: Sendable, Equatable {
        /// The `@@` line.
        var header: String
        var lines: [Line] = []
    }

    struct File: Sendable, Equatable, Identifiable {
        var path: String
        /// Where a renamed file was.
        var original: String?
        var isNew = false
        var isDeleted = false
        var isBinary = false
        var hunks: [Hunk] = []

        var id: String { path }
        var added: Int { count(.added) }
        var removed: Int { count(.removed) }

        private func count(_ kind: Line.Kind) -> Int {
            hunks.reduce(0) { total, hunk in total + hunk.lines.count { $0.kind == kind } }
        }
    }

    var files: [File] = []

    var lineCount: Int {
        files.reduce(0) { $0 + $1.hunks.reduce(0) { $0 + $1.lines.count } }
    }

    init(files: [File] = []) {
        self.files = files
    }

    /// Reads what `git diff` prints, with the `a/` and `b/` prefixes.
    init(_ text: String) {
        // Not `split`: a carriage return and line feed are one character to it.
        var source = text.components(separatedBy: "\n")[...]
        var oldLine = 0
        var newLine = 0
        // Lines of the current hunk still to come, on each side. While there are
        // any, a line is content however much it looks like a header.
        var oldLeft = 0
        var newLeft = 0

        while var line = source.popFirst() {
            if line.hasSuffix("\r") { line.removeLast() }
            if oldLeft > 0 || newLeft > 0, !files.isEmpty, !files[files.count - 1].hunks.isEmpty {
                let content = String(line.dropFirst())
                let read: Line
                switch line.first {
                case "+":
                    read = Line(kind: .added, text: content, new: newLine)
                    newLine += 1
                    newLeft -= 1
                case "-":
                    read = Line(kind: .removed, text: content, old: oldLine)
                    oldLine += 1
                    oldLeft -= 1
                case "\\":
                    continue
                default:
                    read = Line(kind: .context, text: content, old: oldLine, new: newLine)
                    oldLine += 1
                    newLine += 1
                    oldLeft -= 1
                    newLeft -= 1
                }
                let file = files.count - 1
                files[file].hunks[files[file].hunks.count - 1].lines.append(read)
            } else if line.hasPrefix("diff --git ") {
                // The path, until a better line names it.
                let path = line.range(of: " b/", options: .backwards).map { String(line[$0.upperBound...]) }
                files.append(File(path: path ?? line))
            } else if files.isEmpty {
                continue
            } else if line.hasPrefix("@@ ") {
                let ranges = Self.ranges(of: line)
                (oldLine, oldLeft) = ranges.old
                (newLine, newLeft) = ranges.new
                files[files.count - 1].hunks.append(Hunk(header: line))
            } else if line.hasPrefix("new file") {
                files[files.count - 1].isNew = true
            } else if line.hasPrefix("deleted file") {
                files[files.count - 1].isDeleted = true
            } else if line.hasPrefix("rename from ") {
                files[files.count - 1].original = String(line.dropFirst(12))
            } else if line.hasPrefix("rename to ") {
                files[files.count - 1].path = String(line.dropFirst(10))
            } else if line.hasPrefix("+++ b/") {
                // A tab ends a name with spaces in it.
                files[files.count - 1].path = String(line.dropFirst(6).prefix { $0 != "\t" })
            } else if line.hasPrefix("Binary files ") {
                files[files.count - 1].isBinary = true
            }
        }
    }

    /// Where each side of a hunk starts and how many lines it has, from
    /// `@@ -3,7 +3,9 @@`. A count of one is left out.
    private static func ranges(of header: String) -> (old: (Int, Int), new: (Int, Int)) {
        let parts = header.split(separator: " ")
        func range(_ index: Int) -> (Int, Int) {
            guard parts.count > index else { return (0, 0) }
            let numbers = parts[index].dropFirst().split(separator: ",").map { Int($0) ?? 0 }
            return (numbers.first ?? 0, numbers.count > 1 ? numbers[1] : 1)
        }
        return (range(1), range(2))
    }
}
