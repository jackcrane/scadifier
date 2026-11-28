import Foundation
import TreeSitter
import TreeSitterOpenSCAD

/// An immutable Tree-sitter tree. Offsets everywhere are UTF-16 units; the parser is
/// fed UTF-16, so a Tree-sitter byte offset is exactly twice a text offset.
nonisolated final class SyntaxTree: @unchecked Sendable {
    let pointer: OpaquePointer

    init(owning pointer: OpaquePointer) {
        self.pointer = pointer
    }

    deinit { ts_tree_delete(pointer) }

    /// A cheap copy that another thread may read independently.
    func copy() -> SyntaxTree {
        SyntaxTree(owning: ts_tree_copy(pointer))
    }

    var root: SyntaxNode { SyntaxNode(raw: ts_tree_root_node(pointer), tree: self) }

    static var language: OpaquePointer { tree_sitter_openscad() }

    /// Parses `text`, reusing `old` where it is unchanged.
    static func parse(_ text: [UInt16], reusing old: SyntaxTree?, with parser: OpaquePointer) -> SyntaxTree {
        // An empty array has no base address, so parse a placeholder with length zero.
        let tree = (text.isEmpty ? [0] : text).withUnsafeBytes { bytes in
            ts_parser_parse_string_encoding(
                parser,
                old?.pointer,
                bytes.bindMemory(to: CChar.self).baseAddress!,
                UInt32(text.count * 2),
                TSInputEncodingUTF16LE
            )
        }
        return SyntaxTree(owning: tree!)
    }

    static func makeParser() -> OpaquePointer {
        let parser = ts_parser_new()!
        ts_parser_set_language(parser, language)
        return parser
    }

    /// Parses a whole string from scratch.
    static func parse(_ string: String) -> SyntaxTree {
        let parser = makeParser()
        defer { ts_parser_delete(parser) }
        return parse(Array(string.utf16), reusing: nil, with: parser)
    }
}

/// A node, which keeps its tree alive.
nonisolated struct SyntaxNode {
    let raw: TSNode
    let tree: SyntaxTree

    private func wrap(_ node: TSNode) -> SyntaxNode? {
        ts_node_is_null(node) ? nil : SyntaxNode(raw: node, tree: tree)
    }

    var type: String { String(cString: ts_node_type(raw)) }
    var start: Int { Int(ts_node_start_byte(raw)) / 2 }
    var end: Int { Int(ts_node_end_byte(raw)) / 2 }
    var range: NSRange { NSRange(location: start, length: end - start) }
    var startRow: Int { Int(ts_node_start_point(raw).row) }
    var endRow: Int { Int(ts_node_end_point(raw).row) }
    var isNamed: Bool { ts_node_is_named(raw) }
    var isError: Bool { ts_node_is_error(raw) }
    var isMissing: Bool { ts_node_is_missing(raw) }
    var hasError: Bool { ts_node_has_error(raw) }
    var childCount: Int { Int(ts_node_child_count(raw)) }
    var parent: SyntaxNode? { wrap(ts_node_parent(raw)) }

    func child(_ index: Int) -> SyntaxNode? {
        wrap(ts_node_child(raw, UInt32(index)))
    }

    var children: [SyntaxNode] {
        var result: [SyntaxNode] = []
        var cursor = ts_tree_cursor_new(raw)
        defer { ts_tree_cursor_delete(&cursor) }
        guard ts_tree_cursor_goto_first_child(&cursor) else { return result }
        repeat {
            result.append(SyntaxNode(raw: ts_tree_cursor_current_node(&cursor), tree: tree))
        } while ts_tree_cursor_goto_next_sibling(&cursor)
        return result
    }

    /// The child the grammar calls `name`.
    func field(_ name: String) -> SyntaxNode? {
        wrap(ts_node_child_by_field_name(raw, name, UInt32(name.utf8.count)))
    }

    /// Smallest node covering `start..<end`.
    func descendant(from start: Int, to end: Int) -> SyntaxNode? {
        wrap(ts_node_descendant_for_byte_range(raw, UInt32(start * 2), UInt32(end * 2)))
    }

    func isSame(as other: SyntaxNode) -> Bool {
        ts_node_eq(raw, other.raw)
    }

    /// Visits this node and its descendants in document order. Return `false` to
    /// skip a node's children.
    func walk(_ visit: (SyntaxNode) -> Bool) {
        var cursor = ts_tree_cursor_new(raw)
        defer { ts_tree_cursor_delete(&cursor) }
        var depth = 0
        while true {
            let node = SyntaxNode(raw: ts_tree_cursor_current_node(&cursor), tree: tree)
            if visit(node), ts_tree_cursor_goto_first_child(&cursor) {
                depth += 1
                continue
            }
            while depth > 0, !ts_tree_cursor_goto_next_sibling(&cursor) {
                ts_tree_cursor_goto_parent(&cursor)
                depth -= 1
            }
            if depth == 0 { return }
        }
    }
}
