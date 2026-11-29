import Foundation

/// Puts OpenSCAD's `#` on the statement under the cursor, in the text that is
/// rendered rather than the text being edited.
nonisolated enum CursorHighlight {
    /// The statements `#` may precede. Anywhere else it is a syntax error.
    private static let markable: Set<String> = [
        "transform_chain", "for_block", "intersection_for_block", "if_block", "let_block",
        "assign_block", "assert_statement",
    ]

    /// `source` with the outermost statement starting within `line` highlighted, or
    /// unchanged if none starts there.
    static func apply(to source: String, tree: SyntaxTree, line: NSRange) -> String {
        var start: Int?
        tree.root.walk { node in
            guard start == nil, node.end > line.location, node.start < NSMaxRange(line) else { return false }
            if node.start >= line.location, markable.contains(node.type) {
                start = node.start
                return false
            }
            return true
        }
        guard let start else { return source }
        let marked = NSMutableString(string: source)
        marked.insert("#", at: start)
        return marked as String
    }
}
