import Foundation

/// Puts OpenSCAD's `#` on statements marked in the gutter, in the text that is
/// rendered rather than the text being edited.
nonisolated enum HighlightMarks {
    /// The statements `#` may precede. Anywhere else it is a syntax error.
    private static let markable: Set<String> = [
        "transform_chain", "for_block", "intersection_for_block", "if_block", "let_block",
        "assign_block", "assert_statement",
    ]

    /// Where the outermost statement starting within `line` begins, if one does.
    static func statementStart(in tree: SyntaxTree, line: NSRange) -> Int? {
        var start: Int?
        tree.root.walk { node in
            guard start == nil, node.end > line.location, node.start < NSMaxRange(line) else { return false }
            if node.start >= line.location, markable.contains(node.type) {
                start = node.start
                return false
            }
            return true
        }
        return start
    }

    /// `source` with a `#` at each of `marks` where a statement still begins.
    static func apply(_ marks: Set<Int>, to source: String, tree: SyntaxTree) -> String {
        guard !marks.isEmpty else { return source }
        var starts: Set<Int> = []
        tree.root.walk { node in
            if marks.contains(node.start), markable.contains(node.type) { starts.insert(node.start) }
            return true
        }
        let result = NSMutableString(string: source)
        // Last first, so earlier offsets stay where they are.
        for start in starts.sorted(by: >) { result.insert("#", at: start) }
        return result as String
    }
}
