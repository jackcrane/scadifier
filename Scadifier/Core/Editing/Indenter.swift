import Foundation

/// Decides indentation. It reads the syntax tree (when one matches the text) to ignore
/// comments and strings and to pair brackets, and never waits for a parse.
nonisolated struct Indenter {
    var text: NSString
    var tree: SyntaxTree?
    /// One level of indentation.
    var unit = TabSize.unit(TabSize.standard)

    struct Newline: Equatable {
        /// Text to insert at the caret.
        var insertion: String
        /// Caret position relative to the start of the insertion.
        var caret: Int
    }

    /// What Return should insert at `caret`.
    func newline(at caret: Int) -> Newline {
        let lineStart = text.lineRange(for: NSRange(location: caret, length: 0)).location
        let leading = indent(ofLineAt: lineStart, upTo: caret)
        guard let last = lastCodeOffset(before: caret) else { return simple(leading) }

        let character = character(at: last)
        let lastIndent = indent(ofLineAt: last)

        if "{([".contains(character) {
            let inner = lastIndent + unit
            // Between an empty pair, the closer moves to its own line.
            if let next = nextNonSpace(from: caret), ")]}".contains(self.character(at: next)) {
                return Newline(insertion: "\n\(inner)\n\(lastIndent)", caret: 1 + inner.utf16.count)
            }
            return simple(inner)
        }
        // Inside a comment, keep the comment's own indentation.
        if isInComment(caret) { return simple(leading) }

        // A line that cannot end a statement continues onto the next one.
        if continuesStatement(after: last) {
            return simple(indent(ofLineAt: statementHeadLine(last)) + unit)
        }
        if character == ";" || character == "}" {
            return simple(indent(ofLineAt: statementStart(endingAt: last)))
        }
        return simple(leading.isEmpty && last < lineStart ? lastIndent : leading)
    }

    /// The indentation a closing bracket should take when it starts its line.
    func indentForCloser(_ closer: Character, at caret: Int) -> String? {
        let lineStart = text.lineRange(for: NSRange(location: caret, length: 0)).location
        let before = text.substring(with: NSRange(location: lineStart, length: caret - lineStart))
        guard before.allSatisfy({ $0 == " " || $0 == "\t" }),
            let opener = unmatchedOpener(for: closer, before: caret)
        else { return nil }
        return indent(ofLineAt: opener)
    }

    private func simple(_ indent: String) -> Newline {
        Newline(insertion: "\n" + indent, caret: 1 + indent.utf16.count)
    }

    private func character(at offset: Int) -> Character {
        Character(UnicodeScalar(text.character(at: offset)) ?? " ")
    }

    private func indent(ofLineAt offset: Int, upTo limit: Int = .max) -> String {
        var index = text.lineRange(for: NSRange(location: offset, length: 0)).location
        var result = ""
        while index < min(text.length, limit) {
            let unit = text.character(at: index)
            guard unit == 0x20 || unit == 0x09 else { break }
            result.append(unit == 0x20 ? " " : "\t")
            index += 1
        }
        return result
    }

    private func nextNonSpace(from offset: Int) -> Int? {
        var index = offset
        while index < text.length {
            let unit = text.character(at: index)
            if unit == 0x0A { return nil }
            if unit != 0x20 && unit != 0x09 { return index }
            index += 1
        }
        return nil
    }

    private func isInComment(_ offset: Int) -> Bool {
        guard let tree, offset > 0 else { return false }
        var node = tree.root.descendant(from: offset - 1, to: offset)
        while let current = node {
            if current.type == "block_comment", offset < current.end { return true }
            node = current.parent
        }
        return false
    }

    /// The comment covering the character at `offset`.
    private func comment(covering offset: Int) -> SyntaxNode? {
        var node = tree?.root.descendant(from: offset, to: offset + 1)
        while let current = node {
            if current.type == "line_comment" || current.type == "block_comment" { return current }
            node = current.parent
        }
        return nil
    }

    /// Last character before `offset` that is neither whitespace nor comment.
    private func lastCodeOffset(before offset: Int) -> Int? {
        var index = offset - 1
        while index >= 0 {
            if let comment = comment(covering: index) {
                index = comment.start - 1
                continue
            }
            if let scalar = UnicodeScalar(text.character(at: index)),
                !CharacterSet.whitespacesAndNewlines.contains(scalar)
            {
                return index
            }
            index -= 1
        }
        return nil
    }

    /// Whether the code ending at `offset` expects more on the following line.
    private func continuesStatement(after offset: Int) -> Bool {
        let character = character(at: offset)
        // `translate(...)`, `module m()`, `for (...)`, `if (...)`.
        if character == ")" || "=+-*/&|?:<".contains(character) { return true }
        if character == "e", offset >= 3 {
            return text.substring(with: NSRange(location: offset - 3, length: 4)) == "else"
        }
        return false
    }

    /// Start of the line that opens the bracketed group ending at `offset`.
    private func statementHeadLine(_ offset: Int) -> Int {
        guard ")]}".contains(character(at: offset)),
            let opener = partner(of: offset)
        else { return offset }
        return opener
    }

    /// Walks back from a `;` or `}` to the first line of the statement it finishes,
    /// including headers such as `translate()` on earlier lines.
    private func statementStart(endingAt offset: Int) -> Int {
        var current = offset
        if character(at: offset) == "}" {
            current = partner(of: offset) ?? offset
        }
        while true {
            var lineStart = text.lineRange(for: NSRange(location: current, length: 0)).location
            // If this line closes a group opened earlier, jump to the opener's line.
            var index = lineStart
            while index < current {
                if ")]}".contains(character(at: index)), let opener = partner(of: index),
                    opener < lineStart
                {
                    current = opener
                    lineStart = text.lineRange(for: NSRange(location: current, length: 0)).location
                    index = lineStart
                    continue
                }
                index += 1
            }
            guard let previous = lastCodeOffset(before: lineStart), continuesStatement(after: previous)
            else { return lineStart }
            current = statementHeadLine(previous)
        }
    }

    private func partner(of offset: Int) -> Int? {
        if let tree, let found = SyntaxAnalysis.partner(ofBracketAt: offset, in: tree) {
            return found
        }
        let closer = character(at: offset)
        guard ")]}".contains(closer) else { return nil }
        return unmatchedOpener(for: closer, before: offset)
    }

    /// Nearest opener before `offset` that `closer` would pair with.
    private func unmatchedOpener(for closer: Character, before offset: Int) -> Int? {
        let opener: Character = closer == "}" ? "{" : closer == ")" ? "(" : "["
        var depth = 0
        var index = offset - 1
        while index >= 0 {
            if let comment = comment(covering: index) {
                index = comment.start - 1
                continue
            }
            let current = character(at: index)
            if current == closer || current == opener,
                tree.map({ !SyntaxAnalysis.isInCommentOrString(at: index + 1, in: $0) }) ?? true
            {
                if current == closer {
                    depth += 1
                } else if depth == 0 {
                    return index
                } else {
                    depth -= 1
                }
            }
            index -= 1
        }
        return nil
    }
}
