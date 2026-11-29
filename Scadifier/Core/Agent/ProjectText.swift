import Foundation

/// The text of the project's one file, as the file tools see and change it.
nonisolated enum ProjectText {
    /// The app edits one document, so the project is this one file.
    static let path = "main.scad"
    static let maximumBytes = 1_000_000
    static let maximumLines = 20_000
    static let pageLines = 400

    struct Edit: Equatable {
        var old: String
        var new: String
        var replacesAll = false
    }

    struct Failure: Error, Equatable {
        var message: String
    }

    static func check(path: String) throws(Failure) {
        guard path == self.path else {
            throw Failure(
                message: "No such file: \(path). The project is the single file \(self.path); "
                    + "paths are project-relative."
            )
        }
    }

    static func check(size text: String) throws(Failure) {
        guard text.utf8.count <= maximumBytes, lines(of: text).count <= maximumLines else {
            throw Failure(message: "That is too large: the limit is 1 MB and 20,000 lines.")
        }
    }

    static func lines(of text: String) -> [String] {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if lines.last == "" { lines.removeLast() }
        return lines
    }

    /// Lines with their numbers, from `first` (one-based).
    static func numbered(_ lines: [String], from first: Int, through last: Int) -> String {
        guard first <= min(last, lines.count) else { return "" }
        return (max(first, 1)...min(last, lines.count))
            .map { String(format: "%5d→", $0) + lines[$0 - 1] }
            .joined(separator: "\n")
    }

    /// All the edits or none of them, each applied to what the one before left.
    static func apply(_ edits: [Edit], to text: String) throws(Failure) -> String {
        var result = text
        for (number, edit) in edits.enumerated() {
            let which = edits.count > 1 ? "Edit \(number + 1): " : ""
            if edit.old.isEmpty { throw Failure(message: which + "`old_string` is empty.") }
            if edit.old == edit.new {
                throw Failure(message: which + "`new_string` is the same as `old_string`.")
            }
            let matches = result.components(separatedBy: edit.old).count - 1
            if matches == 0 {
                throw Failure(
                    message: which + "`old_string` matches 0 places. Read the file again and copy the "
                        + "text exactly, without line numbers. No edit was applied."
                )
            }
            if matches > 1, !edit.replacesAll {
                throw Failure(
                    message: which + "`old_string` matches \(matches) places. Include more surrounding "
                        + "text, or set `replace_all`. No edit was applied."
                )
            }
            result = result.replacingOccurrences(of: edit.old, with: edit.new, options: .literal)
        }
        return result
    }

    /// The one stretch that differs, widened to whole characters.
    static func change(from old: String, to new: String) -> (range: NSRange, replacement: String) {
        let a = Array(old.utf16)
        let b = Array(new.utf16)
        var start = 0
        while start < a.count, start < b.count, a[start] == b[start] { start += 1 }
        var end = 0
        while end < a.count - start, end < b.count - start, a[a.count - 1 - end] == b[b.count - 1 - end] {
            end += 1
        }
        // Never split a surrogate pair.
        if start > 0, UTF16.isLeadSurrogate(a[start - 1]) { start -= 1 }
        if end > 0, UTF16.isTrailSurrogate(a[a.count - end]) { end -= 1 }
        let replacement = String(decoding: b[start..<(b.count - end)], as: UTF16.self)
        return (NSRange(location: start, length: a.count - start - end), replacement)
    }

    /// The changed region of `new`, with a few lines around it.
    static func region(from old: String, to new: String, around: Int = 6) -> String {
        let a = lines(of: old)
        let b = lines(of: new)
        var start = 0
        while start < a.count, start < b.count, a[start] == b[start] { start += 1 }
        var end = 0
        while end < a.count - start, end < b.count - start, a[a.count - 1 - end] == b[b.count - 1 - end] {
            end += 1
        }
        let last = b.count - end
        return numbered(b, from: start + 1 - around, through: min(last + around, start + 120))
    }

    static func lineChanges(from old: String, to new: String) -> (added: Int, removed: Int) {
        let difference = lines(of: new).difference(from: lines(of: old))
        return (difference.insertions.count, difference.removals.count)
    }

    /// Whether most of what was there has been replaced, as when a new model takes
    /// the place of an old one. Blank lines and braces alone do not count.
    static func isRewrite(from old: String, to new: String) -> Bool {
        func meaningful(_ text: String) -> [String] {
            lines(of: text)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.allSatisfy { "{}();".contains($0) } }
        }
        let before = meaningful(old)
        let after = meaningful(new)
        guard !after.isEmpty else { return false }
        guard !before.isEmpty else { return true }
        return after.difference(from: before).removals.count * 10 >= before.count * 6
    }

    /// Top-level parameters and the signatures of modules and functions.
    static func outline(of text: String) -> [String] {
        var result: [String] = []
        var depth = 0
        let declaration = /^\s*(module|function)\s+\w+\s*\([^)]*\)/
        let assignment = /^\s*(\$?\w+)\s*=\s*([^;]+);/
        for (number, line) in lines(of: text).enumerated() {
            if let match = line.firstMatch(of: declaration) {
                let signature = String(match.0).trimmingCharacters(in: .whitespaces)
                result.append("\(number + 1): \(signature)")
            } else if depth == 0, let match = line.firstMatch(of: assignment) {
                result.append("\(number + 1): \(match.1) = \(match.2)")
            }
            let code = line.split(separator: "//", maxSplits: 1, omittingEmptySubsequences: false)[0]
            depth += code.count { $0 == "{" } - code.count { $0 == "}" }
            if result.count >= 100 { break }
        }
        return result
    }
}
