import Foundation

/// What, at a place in the text, has documentation to show.
nonisolated struct HoverTarget: Equatable {
    enum Subject: Equatable {
        /// A name to look up among the symbol sources.
        case name(String, isCall: Bool)
        case modifier(String)
        case operation(String)
    }

    var range: NSRange
    var subject: Subject

    static func at(_ offset: Int, in text: NSString, tree: SyntaxTree) -> HoverTarget? {
        guard offset >= 0, offset < text.length,
            !SyntaxAnalysis.isInCommentOrString(at: offset + 1, in: tree)
        else { return nil }
        return word(at: offset, in: text) ?? token(at: offset, in: tree)
    }

    private static func word(at offset: Int, in text: NSString) -> HoverTarget? {
        func isPart(_ index: Int) -> Bool {
            guard index >= 0, index < text.length, let scalar = Unicode.Scalar(text.character(at: index))
            else { return false }
            return scalar == "_" || scalar.isASCII && scalar.properties.isAlphabetic
                || ("0"..."9").contains(scalar)
        }
        var start = offset
        // On the `$` of a special variable.
        if !isPart(start), text.character(at: start) == 0x24 { start += 1 }
        guard isPart(start) else { return nil }
        var end = start
        while isPart(start - 1) { start -= 1 }
        while isPart(end) { end += 1 }
        // Numbers have nothing to explain.
        let first = text.character(at: start)
        guard first < 0x30 || first > 0x39 else { return nil }
        if start > 0, text.character(at: start - 1) == 0x24 { start -= 1 }

        var next = end
        while next < text.length, [0x20, 0x09, 0x0A].contains(text.character(at: next)) { next += 1 }
        let isCall = next < text.length && text.character(at: next) == 0x28
        let range = NSRange(location: start, length: end - start)
        return HoverTarget(range: range, subject: .name(text.substring(with: range), isCall: isCall))
    }

    /// A modifier or an operator, told apart by where the tree puts it: `%` and `*`
    /// are both.
    private static func token(at offset: Int, in tree: SyntaxTree) -> HoverTarget? {
        guard let node = tree.root.descendant(from: offset, to: offset + 1) else { return nil }
        // The character itself is an unnamed child of the `modifier` node.
        let modifier = node.type == "modifier" ? node.child(0) : node
        if let modifier, node.type == "modifier" || node.parent?.type == "modifier" {
            return HoverTarget(range: modifier.range, subject: .modifier(modifier.type))
        }
        let operations = ["binary_expression", "unary_expression", "ternary_expression"]
        guard !node.isNamed, let parent = node.parent, operations.contains(parent.type),
            BuiltinOperators.operators[node.type] != nil
        else { return nil }
        return HoverTarget(range: node.range, subject: .operation(node.type))
    }
}
