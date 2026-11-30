import Foundation

/// One entry of a file's outline.
nonisolated struct OutlineItem: Sendable, Equatable, Identifiable {
    enum Kind: String, Sendable {
        /// A heading from a `/* [Name] */` or `// MARK: Name` comment.
        case section
        /// `include` or `use`.
        case file
        case variable
        case function
        case module
        /// A call that makes geometry, such as `cube` or `difference`.
        case shape
        /// `for`, `if`, `else`, `let`, or bare braces.
        case control
        /// In a project: a folder, and one of its files.
        case folder
        case document
    }

    /// Stable while the item is edited around, so it can stay expanded.
    var id: String
    var kind: Kind
    var name: String
    /// Parameters, a value, or the transforms wrapped around a shape.
    var detail = ""
    /// Where a jump puts the caret.
    var nameRange: NSRange
    /// All of the item's text, for finding what the caret is in.
    var range: NSRange
    /// The `*`, `!`, `#` or `%` in front of a shape.
    var modifiers = ""
    var children: [OutlineItem] = []
    /// In a project, the path of the file it is in, if that is saved.
    var file: String?
}

nonisolated extension [OutlineItem] {
    /// The innermost item holding `offset`, preceded by its ancestors.
    func path(to offset: Int) -> [OutlineItem] {
        // Ends are included: a caret just after `;` still belongs to that statement.
        // The later item wins where two touch.
        guard
            let item = last(where: {
                $0.kind != .section && offset >= $0.range.location && offset <= NSMaxRange($0.range)
            })
        else { return [] }
        return [item] + item.children.path(to: offset)
    }

    /// The items whose name or detail holds `query`, with the ancestors leading there.
    func matching(_ query: String) -> [OutlineItem] {
        compactMap { item in
            if item.kind != .section, item.name.localizedCaseInsensitiveContains(query) {
                return item
            }
            var copy = item
            copy.children = item.children.matching(query)
            return copy.children.isEmpty ? nil : copy
        }
    }
}
