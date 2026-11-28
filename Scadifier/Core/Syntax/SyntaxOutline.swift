import Foundation

/// Builds a file's outline from its syntax tree.
///
/// The top level lists what the file declares and draws, in the order written.
/// A chain such as `translate(…) color(…) lid();` is one entry, named for what is
/// finally drawn, with the rest as its detail.
nonisolated enum SyntaxOutline {
    static func outline(of tree: SyntaxTree, text: [UInt16]) -> [OutlineItem] {
        var builder = Builder(text: text)
        return builder.items(in: tree.root.children, parent: "", isTopLevel: true)
    }

    private struct Builder {
        let text: [UInt16]

        /// How deep nesting is followed; far beyond real programs.
        private let depthLimit = 64
        private var depth = 0

        init(text: [UInt16]) {
            self.text = text
        }

        mutating func items(in nodes: [SyntaxNode], parent: String, isTopLevel: Bool) -> [OutlineItem] {
            guard depth < depthLimit else { return [] }
            depth += 1
            defer { depth -= 1 }

            var found: [OutlineItem] = []
            for node in nodes {
                collect(node, isTopLevel: isTopLevel, into: &found)
            }
            // Number repeats so each entry has an identity of its own.
            var seen: [String: Int] = [:]
            return found.map { item in
                let key = "\(item.kind.rawValue):\(item.name)"
                let count = seen[key, default: 0]
                seen[key] = count + 1
                var item = item
                item.id = "\(parent)/\(key):\(count)"
                // Children were built before this identity was known; prefix it on.
                item.children = prefixed(item.children, with: item.id)
                return item
            }
        }

        private func prefixed(_ items: [OutlineItem], with prefix: String) -> [OutlineItem] {
            items.map { item in
                var item = item
                item.id = prefix + item.id
                item.children = prefixed(item.children, with: prefix)
                return item
            }
        }

        private mutating func collect(
            _ node: SyntaxNode,
            isTopLevel: Bool,
            into found: inout [OutlineItem]
        ) {
            switch node.type {
            case "module_item":
                guard let name = node.field("name") else { return }
                let body = node.field("body").map { statements(of: $0) } ?? []
                found.append(
                    item(
                        .module,
                        string(name),
                        node,
                        at: name,
                        detail: parameters(of: node),
                        children: items(in: body, parent: "", isTopLevel: false)
                    )
                )
            case "function_item":
                guard let name = node.field("name") else { return }
                found.append(
                    item(
                        .function,
                        string(name),
                        node,
                        at: name,
                        detail: parameters(of: node)
                    )
                )
            case "var_declaration":
                // Only the file's own settings; locals would bury the structure.
                guard isTopLevel,
                    let assignment = node.children.first(where: { $0.type == "assignment" }),
                    let name = assignment.field("name")
                else { return }
                found.append(
                    item(
                        .variable,
                        string(name),
                        node,
                        at: name,
                        detail: assignment.field("value").map(summary) ?? ""
                    )
                )
            case "include_statement", "use_statement":
                guard let path = node.children.first(where: { $0.type == "include_path" }) else { return }
                let name = string(path).trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
                found.append(
                    item(
                        .file,
                        name,
                        node,
                        at: path,
                        detail: node.type == "use_statement" ? "use" : "include"
                    )
                )
            case "transform_chain":
                if let chain = chain(node) { found.append(chain) }
            case "for_block", "intersection_for_block", "let_block", "assign_block":
                guard let keyword = node.child(0) else { return }
                let assignments = node.children.first { $0.type == "assignments" }
                let body = node.field("body").map { statements(of: $0) } ?? []
                found.append(
                    item(
                        .control,
                        keyword.type,
                        node,
                        at: keyword,
                        detail: assignments.map(summary) ?? "",
                        children: items(in: body, parent: "", isTopLevel: false)
                    )
                )
            case "if_block":
                conditional(node, into: &found)
            case "union_block":
                guard let brace = node.child(0) else { return }
                let children = items(in: node.children, parent: "", isTopLevel: false)
                if !children.isEmpty {
                    found.append(item(.control, "group", node, at: brace, children: children))
                }
            case "assert_statement":
                for child in node.children {
                    collect(child, isTopLevel: isTopLevel, into: &found)
                }
            case "line_comment", "block_comment":
                if isTopLevel, let section = section(node) { found.append(section) }
            case "ERROR":
                // Half-typed text: keep whatever inside it still makes sense.
                depth += 1
                defer { depth -= 1 }
                guard depth < depthLimit else { return }
                for child in node.children {
                    collect(child, isTopLevel: isTopLevel, into: &found)
                }
            default:
                break
            }
        }

        /// `translate() rotate() cube();` or `difference() { … }`.
        private mutating func chain(_ node: SyntaxNode) -> OutlineItem? {
            var calls: [SyntaxNode] = []
            var modifiers = ""
            var current = node
            var body: [SyntaxNode] = []
            var tail: SyntaxNode?
            // Follow single statements down to what they end in.
            while current.type == "transform_chain" {
                var next: SyntaxNode?
                for child in current.children {
                    switch child.type {
                    case "modifier": modifiers += string(child)
                    case "module_call": calls.append(child)
                    case "line_comment", "block_comment": break
                    // `statement` is a supertype, so what follows appears as itself.
                    // A closing `;` is anonymous and ends the chain.
                    default: if child.isNamed { next = child }
                    }
                }
                guard let next else { break }
                if next.type == "union_block" {
                    body = next.children
                } else if next.type != "transform_chain" {
                    tail = next
                }
                current = next
                if calls.count >= depthLimit { break }
            }
            guard let last = calls.last, let name = last.field("name") else { return nil }
            // Messages, not geometry.
            if ["echo", "assert"].contains(string(name)), body.isEmpty { return nil }
            let wrappers = calls.dropLast().compactMap { $0.field("name").map(string) }

            // A chain ending in `for` or `if` is that block, wrapped.
            if let tail, ["for_block", "intersection_for_block", "if_block", "let_block"].contains(tail.type)
            {
                var inner: [OutlineItem] = []
                collect(tail, isTopLevel: false, into: &inner)
                if var first = inner.first {
                    first.detail = (wrappers + [string(name)]).joined(separator: " › ")
                    first.range = node.range
                    first.modifiers = modifiers + first.modifiers
                    return first
                }
            }

            var result = item(
                .shape,
                string(name),
                node,
                at: name,
                detail: wrappers.joined(separator: " › "),
                children: items(in: body, parent: "", isTopLevel: false)
            )
            result.modifiers = modifiers
            return result
        }

        private mutating func conditional(_ node: SyntaxNode, into found: inout [OutlineItem]) {
            guard let keyword = node.child(0) else { return }
            let consequence = node.field("consequence")
            let body = consequence.map { statements(of: $0) } ?? []
            var first = item(
                .control,
                "if",
                node,
                at: keyword,
                detail: node.field("condition").map(summary) ?? "",
                children: items(in: body, parent: "", isTopLevel: false)
            )
            let children = node.children
            guard let otherwise = children.firstIndex(where: { $0.type == "else" }),
                otherwise + 1 < children.count
            else {
                found.append(first)
                return
            }
            // `else` sits beside its `if`, and each covers only its own branch.
            let branch = children[otherwise + 1]
            first.range.length = max(0, children[otherwise].start - first.range.location)
            found.append(first)
            var second = item(
                .control,
                "else",
                node,
                at: children[otherwise],
                children: items(in: statements(of: branch), parent: "", isTopLevel: false)
            )
            second.range = NSRange(
                location: children[otherwise].start,
                length: node.end - children[otherwise].start
            )
            found.append(second)
        }

        /// What a statement holds: a block's items, or the statement itself.
        private func statements(of node: SyntaxNode) -> [SyntaxNode] {
            node.type == "union_block" ? node.children : [node]
        }

        /// `(a, b = 2)`, or nothing for an empty list: `()` on every row says little.
        private func parameters(of node: SyntaxNode) -> String {
            let list = node.field("parameters").map(summary) ?? ""
            return list == "()" ? "" : list
        }

        private func section(_ node: SyntaxNode) -> OutlineItem? {
            var body = Substring(string(node))
            let title: Substring
            if node.type == "block_comment" {
                body = body.dropFirst(2).dropLast(2)
                let trimmed = body.drop(while: \.isWhitespace)
                guard trimmed.first == "[", let close = trimmed.lastIndex(of: "]") else { return nil }
                title = trimmed[trimmed.index(after: trimmed.startIndex)..<close]
            } else {
                let trimmed = body.dropFirst(2).drop(while: \.isWhitespace)
                guard trimmed.hasPrefix("MARK:") else { return nil }
                title = trimmed.dropFirst(5).drop { $0.isWhitespace || $0 == "-" }
            }
            let name = title.trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : item(.section, name, node, at: node)
        }

        private func item(
            _ kind: OutlineItem.Kind,
            _ name: String,
            _ node: SyntaxNode,
            at target: SyntaxNode,
            detail: String = "",
            children: [OutlineItem] = []
        ) -> OutlineItem {
            OutlineItem(
                id: "",
                kind: kind,
                name: name,
                detail: detail,
                nameRange: target.range,
                range: node.range,
                children: children
            )
        }

        private func string(_ node: SyntaxNode) -> String {
            let end = min(node.end, text.count)
            return String(decoding: text[min(node.start, end)..<end], as: UTF16.self)
        }

        /// A node's text on one line, cut short.
        private func summary(_ node: SyntaxNode) -> String {
            let end = min(node.end, text.count, node.start + 120)
            let raw = String(decoding: text[min(node.start, end)..<end], as: UTF16.self)
            let flat = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return flat.count > 60 ? flat.prefix(59) + "…" : flat
        }
    }
}
