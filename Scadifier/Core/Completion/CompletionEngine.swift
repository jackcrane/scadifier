import Foundation

/// Collects symbols from every source, then filters and ranks them off the main thread.
actor CompletionEngine {
    private let sources: [any SymbolSource]

    init(sources: [any SymbolSource] = [BuiltinSymbolSource()]) {
        self.sources = sources
    }

    func completions(for context: CompletionContext) async -> [Symbol] {
        guard !context.prefix.isEmpty else { return [] }
        var all: [Symbol] = []
        for source in sources {
            all += await source.symbols(in: context)
        }
        return Self.rank(all, matching: context.prefix)
    }

    /// The documented symbol a call refers to, from whichever source has it.
    func symbol(named name: String, context: CompletionContext) async -> Symbol? {
        for source in sources {
            if let found = await source.symbols(in: context).first(where: { $0.name == name && $0.isCallable }
            ) {
                return found
            }
        }
        return nil
    }

    /// The documented symbol of that name, callable or not as asked.
    func symbol(named name: String, callable: Bool, context: CompletionContext) async -> Symbol? {
        for source in sources {
            let found = await source.symbols(in: context).first {
                // Keywords such as `for` are listed as modules, and variables take
                // no parentheses.
                $0.name == name && (!$0.isCallable || callable)
            }
            if let found { return found }
        }
        return nil
    }

    struct Call: Equatable {
        var name: String
        var nameRange: NSRange
    }

    /// The innermost named call whose parentheses hold `caret`. Looks a bounded
    /// distance back, so it is cheap enough to run on each keystroke.
    nonisolated static func enclosingCall(in text: NSString, caret: Int) -> Call? {
        var index = text.lineRange(for: NSRange(location: max(0, caret - 2_000), length: 0)).location
        var open: [Int] = []
        var quote = false
        while index < caret {
            let unit = text.character(at: index)
            let next = index + 1 < caret ? text.character(at: index + 1) : 0
            if quote {
                if unit == 0x5C { index += 1 } else if unit == 0x22 { quote = false }
            } else if unit == 0x22 {
                quote = true
            } else if unit == 0x2F, next == 0x2F {
                while index < caret, text.character(at: index) != 0x0A { index += 1 }
                if index >= caret { return nil }  // typing inside a comment
            } else if unit == 0x2F, next == 0x2A {
                let rest = NSRange(location: index + 2, length: max(0, caret - index - 2))
                let end = text.range(of: "*/", options: .literal, range: rest)
                if end.location == NSNotFound { return nil }
                index = end.location + 1
            } else if unit == 0x28 {
                open.append(index)
            } else if unit == 0x29 {
                _ = open.popLast()
            } else if unit == 0x7B || unit == 0x7D {
                open = []  // a block boundary ends any unfinished call
            }
            index += 1
        }
        for parenthesis in open.reversed() {
            var end = parenthesis
            while end > 0, text.character(at: end - 1) == 0x20 { end -= 1 }
            if let range = prefixRange(in: text, caret: end) {
                return Call(name: text.substring(with: range), nameRange: range)
            }
            // A bare group, such as `(a + b)`: look further out.
        }
        return nil
    }

    /// Prefix matches first (case-sensitive ahead of not), then names that merely
    /// contain the fragment after an underscore.
    nonisolated static func rank(_ symbols: [Symbol], matching prefix: String) -> [Symbol] {
        let lowered = prefix.lowercased()
        var seen: Set<String> = []
        return
            symbols
            .compactMap { symbol -> (Int, Symbol)? in
                let name = symbol.name.lowercased()
                let score: Int
                if symbol.name.hasPrefix(prefix) {
                    score = 0
                } else if name.hasPrefix(lowered) {
                    score = 1
                } else if lowered.count >= 2, name.contains("_" + lowered) {
                    score = 2
                } else {
                    return nil
                }
                return seen.insert(symbol.id).inserted ? (score, symbol) : nil
            }
            .sorted {
                ($0.0, $0.1.name.count, $0.1.name) < ($1.0, $1.1.name.count, $1.1.name)
            }
            .map(\.1)
    }

    /// The identifier fragment ending at `caret`, or `nil` where completion makes no sense.
    nonisolated static func prefixRange(in text: NSString, caret: Int) -> NSRange? {
        var start = caret
        while start > 0, isIdentifier(text.character(at: start - 1)) { start -= 1 }
        if start > 0, text.character(at: start - 1) == 0x24 { start -= 1 }  // $
        guard start < caret else { return nil }
        let first = text.character(at: start)
        if first >= 0x30, first <= 0x39 { return nil }  // a number
        // Member access, and the name being declared after `module` / `function`.
        if start > 0, text.character(at: start - 1) == 0x2E { return nil }
        var end = start
        while end > 0, text.character(at: end - 1) == 0x20 { end -= 1 }
        if end < start {
            for keyword in ["module", "function"] {
                let length = keyword.utf16.count
                if end >= length,
                    text.substring(with: NSRange(location: end - length, length: length)) == keyword
                {
                    return nil
                }
            }
        }
        return NSRange(location: start, length: caret - start)
    }

    private nonisolated static func isIdentifier(_ unit: unichar) -> Bool {
        unit == 0x5F || (unit >= 0x30 && unit <= 0x39) || (unit >= 0x41 && unit <= 0x5A)
            || (unit >= 0x61 && unit <= 0x7A)
    }
}
