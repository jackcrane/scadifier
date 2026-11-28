import Foundation
import TreeSitter

/// A colored stretch of text.
nonisolated struct HighlightSpan: Sendable, Equatable {
    var range: NSRange
    var kind: TokenKind
}

/// The grammar's highlight query plus a few additions, with its predicates evaluated
/// (the Tree-sitter C library leaves that to the host).
nonisolated final class HighlightQuery: @unchecked Sendable {
    private enum Argument {
        case capture(UInt32)
        case text(String)
    }

    private struct Predicate {
        var name: String
        var arguments: [Argument]
    }

    private let query: OpaquePointer
    private var kinds: [TokenKind?] = []
    private var predicates: [[Predicate]] = []

    static let shared: HighlightQuery? = {
        guard
            let url = Bundle.main.url(forResource: "openscad-highlights", withExtension: "scm"),
            let source = try? String(contentsOf: url, encoding: .utf8)
        else { return nil }
        return HighlightQuery(source: source + "\n" + additions)
    }()

    /// Coverage the upstream query lacks. Later patterns win over earlier ones.
    static var additions: String {
        let functions = BuiltinSymbols.all
            .filter { $0.kind == .function }
            .map { "\"\($0.name)\"" }
            .joined(separator: " ")
        let modules = BuiltinSymbols.all
            .filter { $0.kind == .module && !BuiltinSymbols.keywords.contains($0.name) }
            .map { "\"\($0.name)\"" }
            .joined(separator: " ")
        return """
            (module_call name: (identifier) @function.builtin (#any-of? @function.builtin \(modules)))
            (function_call name: (identifier) @function.builtin.value
              (#any-of? @function.builtin.value \(functions)))
            ["each" "echo"] @keyword
            ["|" "&" "~" "<<" ">>"] @operator
            (undef) @boolean
            """
    }

    init?(source: String) {
        var errorOffset: UInt32 = 0
        var errorType = TSQueryErrorNone
        let created = source.withCString {
            ts_query_new(SyntaxTree.language, $0, UInt32(strlen($0)), &errorOffset, &errorType)
        }
        guard let created else { return nil }
        query = created

        for id in 0..<ts_query_capture_count(created) {
            var length: UInt32 = 0
            let name = ts_query_capture_name_for_id(created, id, &length)!
            kinds.append(TokenKind.forCapture(String(cString: name)))
        }
        for pattern in 0..<ts_query_pattern_count(created) {
            predicates.append(Self.predicates(of: created, pattern: pattern))
        }
    }

    deinit { ts_query_delete(query) }

    private static func predicates(of query: OpaquePointer, pattern: UInt32) -> [Predicate] {
        var count: UInt32 = 0
        guard let steps = ts_query_predicates_for_pattern(query, pattern, &count) else { return [] }
        var result: [Predicate] = []
        var name: String?
        var arguments: [Argument] = []
        for index in 0..<Int(count) {
            let step = steps[index]
            switch step.type {
            case TSQueryPredicateStepTypeDone:
                if let name { result.append(Predicate(name: name, arguments: arguments)) }
                name = nil
                arguments = []
            case TSQueryPredicateStepTypeCapture:
                arguments.append(.capture(step.value_id))
            default:
                var length: UInt32 = 0
                let value = String(cString: ts_query_string_value_for_id(query, step.value_id, &length)!)
                if name == nil { name = value } else { arguments.append(.text(value)) }
            }
        }
        return result
    }

    private func passes(_ match: TSQueryMatch, text: [UInt16]) -> Bool {
        func captured(_ id: UInt32) -> String? {
            for index in 0..<Int(match.capture_count) where match.captures[index].index == id {
                let node = match.captures[index].node
                let start = Int(ts_node_start_byte(node)) / 2
                let end = min(Int(ts_node_end_byte(node)) / 2, text.count)
                return String(decoding: text[start..<end], as: UTF16.self)
            }
            return nil
        }
        for predicate in predicates[Int(match.pattern_index)] {
            let values = predicate.arguments.map { argument -> String? in
                switch argument {
                case .capture(let id): captured(id)
                case .text(let value): value
                }
            }
            guard let subject = values.first ?? nil else { continue }
            switch predicate.name {
            case "eq?":
                if values.count > 1, values[1] != subject { return false }
            case "any-of?":
                if !values.dropFirst().contains(subject) { return false }
            default:
                break  // `set!` and other directives do not filter.
            }
        }
        return true
    }

    /// Spans overlapping `range`, ordered so that painting them in order is correct.
    func spans(in tree: SyntaxTree, text: [UInt16], range: NSRange) -> [HighlightSpan] {
        let cursor = ts_query_cursor_new()!
        defer { ts_query_cursor_delete(cursor) }
        ts_query_cursor_set_byte_range(cursor, UInt32(range.location * 2), UInt32(NSMaxRange(range) * 2))
        ts_query_cursor_exec(cursor, query, tree.root.raw)

        var found: [(span: HighlightSpan, pattern: UInt16)] = []
        var match = TSQueryMatch()
        var captureIndex: UInt32 = 0
        while ts_query_cursor_next_capture(cursor, &match, &captureIndex) {
            let capture = match.captures[Int(captureIndex)]
            guard let kind = kinds[Int(capture.index)], passes(match, text: text) else { continue }
            let start = Int(ts_node_start_byte(capture.node)) / 2
            let end = Int(ts_node_end_byte(capture.node)) / 2
            let span = HighlightSpan(range: NSRange(location: start, length: end - start), kind: kind)
            found.append((span, match.pattern_index))
        }
        // Outer before inner, and for the same node, later patterns last.
        found.sort {
            if $0.span.range.location != $1.span.range.location {
                return $0.span.range.location < $1.span.range.location
            }
            if $0.span.range.length != $1.span.range.length {
                return $0.span.range.length > $1.span.range.length
            }
            return $0.pattern < $1.pattern
        }
        return found.map(\.span)
    }
}
