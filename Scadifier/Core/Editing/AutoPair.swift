import Foundation

/// Rules for auto-closing and overtyping brackets and quotes.
nonisolated enum AutoPair {
    static let pairs: [String: String] = ["(": ")", "[": "]", "{": "}", "\"": "\""]

    enum Action: Equatable {
        /// Insert the typed text as usual.
        case insert
        /// Insert the opener and its closer, leaving the caret between them.
        case insertPair(String)
        /// Step over an auto-inserted closer.
        case overtype
        /// Surround the selection.
        case wrap(String, String)
    }

    /// - Parameters:
    ///   - autoClosers: offsets of closers this editor inserted and may overtype.
    ///   - inCommentOrString: whether the caret is inside a comment or string.
    static func action(
        typing typed: String,
        selection: NSRange,
        text: NSString,
        autoClosers: Set<Int>,
        inCommentOrString: Bool
    ) -> Action {
        let caret = selection.location
        let next = caret < text.length ? text.substring(with: NSRange(location: caret, length: 1)) : ""

        if selection.length > 0 {
            if let closer = pairs[typed] { return .wrap(typed, closer) }
            return .insert
        }
        if next == typed, autoClosers.contains(caret) { return .overtype }

        guard let closer = pairs[typed], !inCommentOrString else { return .insert }
        // Only pair when what follows could not be the thing being wrapped.
        let allowedNext = next.isEmpty || " \t\n)]},;:".contains(next)
        guard allowedNext else { return .insert }

        if typed == "\"" {
            let previous = caret > 0 ? text.character(at: caret - 1) : 0
            if let scalar = UnicodeScalar(previous), CharacterSet.alphanumerics.contains(scalar) {
                return .insert
            }
            if hasOpenQuote(in: text, before: caret) { return .insert }
        }
        return .insertPair(typed + closer)
    }

    /// Whether the caret's line has a string that is still open, which the next quote closes.
    static func hasOpenQuote(in text: NSString, before caret: Int) -> Bool {
        var index = text.lineRange(for: NSRange(location: caret, length: 0)).location
        var open = false
        while index < caret {
            let unit = text.character(at: index)
            if open, unit == 0x5C {
                index += 1
            }  // backslash escape
            else if unit == 0x22 {
                open.toggle()
            } else if !open, unit == 0x2F, index + 1 < caret, text.character(at: index + 1) == 0x2F {
                break
            }
            index += 1
        }
        return open
    }

    /// Whether Backspace at `caret` should remove both halves of an empty pair.
    static func deletesPair(text: NSString, caret: Int, autoClosers: Set<Int>) -> Bool {
        guard caret > 0, caret < text.length, autoClosers.contains(caret) else { return false }
        let previous = text.substring(with: NSRange(location: caret - 1, length: 1))
        let next = text.substring(with: NSRange(location: caret, length: 1))
        return pairs[previous] == next
    }
}
