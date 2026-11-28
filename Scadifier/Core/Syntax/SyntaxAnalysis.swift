import Foundation

/// A stretch of text that can be collapsed.
nonisolated struct FoldRange: Sendable, Equatable {
    /// Zero-based line carrying the fold control.
    var line: Int
    /// Text hidden while folded.
    var hidden: NSRange
}

nonisolated struct SyntaxIssue: Sendable, Equatable {
    var range: NSRange
    var message: String
}

/// Pure functions over a syntax tree.
nonisolated enum SyntaxAnalysis {
    static let openers: [String: String] = ["{": "}", "(": ")", "[": "]"]
    static let closers: [String: String] = ["}": "{", ")": "(", "]": "["]

    // MARK: Errors

    static func issues(in tree: SyntaxTree, lines: LineIndex, limit: Int = 100) -> [SyntaxIssue] {
        var result: [SyntaxIssue] = []
        tree.root.walk { node in
            guard result.count < limit, node.hasError || node.isMissing else { return false }
            if node.isMissing {
                // Point at the last character before the gap, which is where the fix goes.
                let location = max(0, node.start - 1)
                result.append(
                    SyntaxIssue(
                        range: NSRange(location: location, length: min(1, lines.length - location)),
                        message: "Syntax error: missing “\(node.type)”"
                    )
                )
                return false
            }
            if node.isError {
                // An error node can swallow the rest of the file; mark only its first line.
                let line = lines.contentRange(ofLine: lines.line(at: node.start))
                var end = min(node.end, NSMaxRange(line))
                var start = node.start
                if end <= start {
                    start = max(0, start - 1)
                    end = min(lines.length, start + 1)
                }
                result.append(
                    SyntaxIssue(
                        range: NSRange(location: start, length: end - start),
                        message: "Syntax error"
                    )
                )
                return false
            }
            return true
        }
        return result
    }

    // MARK: Folding

    static func folds(in tree: SyntaxTree, text: [UInt16], lines: LineIndex) -> [FoldRange] {
        var byLine: [Int: FoldRange] = [:]

        func add(line: Int, from: Int, to: Int) {
            guard to > from, lines.line(at: to) > line else { return }
            let fold = FoldRange(line: line, hidden: NSRange(location: from, length: to - from))
            if let existing = byLine[line], existing.hidden.length >= fold.hidden.length { return }
            byLine[line] = fold
        }

        // Consecutive whole-line `//` comments.
        var run: (first: Int, last: Int, end: Int)?
        func closeRun() {
            if let run, run.last > run.first {
                add(line: run.first, from: NSMaxRange(lines.contentRange(ofLine: run.first)), to: run.end)
            }
            run = nil
        }

        tree.root.walk { node in
            switch node.type {
            case "union_block", "list", "arguments", "parameters":
                guard node.endRow > node.startRow, node.childCount >= 2,
                    let open = node.child(0), let close = node.child(node.childCount - 1),
                    openers[open.type] == close.type, !close.isMissing
                else { return true }
                add(line: node.startRow, from: open.end, to: close.start)
            case "module_item", "function_item":
                // Braced bodies fold at their brace; this covers unbraced ones.
                let braced = node.children.contains { child in
                    child.type == "union_block"
                        || (child.type == "statement" && child.child(0)?.type == "union_block")
                }
                if !braced {
                    let first = lines.contentRange(ofLine: node.startRow)
                    add(line: node.startRow, from: NSMaxRange(first), to: node.end)
                }
            case "block_comment":
                if node.endRow > node.startRow {
                    let first = lines.contentRange(ofLine: node.startRow)
                    add(line: node.startRow, from: NSMaxRange(first), to: node.end - 2)
                }
                return false
            case "line_comment":
                let lineStart = lines.start(ofLine: node.startRow)
                let ownLine = text[lineStart..<node.start].allSatisfy { $0 == 0x20 || $0 == 0x09 }
                if ownLine {
                    if let current = run, node.startRow == current.last + 1 {
                        run = (current.first, node.startRow, node.end)
                    } else {
                        closeRun()
                        run = (node.startRow, node.startRow, node.end)
                    }
                }
                return false
            default:
                break
            }
            return true
        }
        closeRun()
        return byLine.values.sorted { $0.line < $1.line }
    }

    // MARK: Brackets

    /// The bracket token at `offset`, if it is a real one (not inside a string or comment).
    private static func bracket(at offset: Int, in tree: SyntaxTree) -> SyntaxNode? {
        guard offset >= 0, let node = tree.root.descendant(from: offset, to: offset + 1),
            node.start == offset, node.end == offset + 1, !node.isNamed,
            openers[node.type] != nil || closers[node.type] != nil
        else { return nil }
        return node
    }

    /// Offset of the bracket pairing with the one at `offset`.
    static func partner(ofBracketAt offset: Int, in tree: SyntaxTree) -> Int? {
        guard let node = bracket(at: offset, in: tree), let parent = node.parent else { return nil }
        let siblings = parent.children
        guard let index = siblings.firstIndex(where: { $0.isSame(as: node) }) else { return nil }
        let isOpener = openers[node.type] != nil
        let wanted = (isOpener ? openers[node.type] : closers[node.type])!
        let candidates = isOpener ? Array(siblings[(index + 1)...]) : Array(siblings[..<index].reversed())
        var depth = 0
        for sibling in candidates where !sibling.isMissing {
            if sibling.type == node.type { depth += 1 }
            if sibling.type == wanted {
                if depth == 0 { return sibling.start }
                depth -= 1
            }
        }
        return nil
    }

    /// The pair to highlight for a caret at `caret`: the bracket just before it, else just after.
    static func bracketPair(at caret: Int, in tree: SyntaxTree, length: Int) -> (Int, Int)? {
        for offset in [caret - 1, caret] where offset >= 0 && offset < length {
            if let other = partner(ofBracketAt: offset, in: tree) { return (offset, other) }
        }
        return nil
    }

    // MARK: Context

    /// Whether text typed at `offset` would land inside a comment or a string.
    static func isInCommentOrString(at offset: Int, in tree: SyntaxTree) -> Bool {
        guard offset > 0, var node = tree.root.descendant(from: offset - 1, to: offset) else {
            return false
        }
        while true {
            switch node.type {
            case "line_comment":
                if offset > node.start + 1 && offset <= node.end { return true }
            case "block_comment":
                if offset > node.start + 1 && offset < node.end { return true }
            case "string", "include_path":
                if offset > node.start && offset < node.end { return true }
            default:
                break
            }
            guard let parent = node.parent else { return false }
            node = parent
        }
    }
}
