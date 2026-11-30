import Foundation

/// The `include <…>` and `use <…>` statements of a program.
nonisolated enum SourceReferences {
    struct Reference: Equatable {
        /// As written between the brackets.
        var path: String
        /// Where that is, in UTF-16 units.
        var range: NSRange
        /// From the keyword past the closing bracket.
        var statement: NSRange
    }

    static func references(in text: String) -> [Reference] {
        let code = blanked(Array(text.utf16))
        let source = String(decoding: code, as: UTF16.self) as NSString
        let original = text as NSString
        let pattern = try! NSRegularExpression(pattern: "(?<![A-Za-z0-9_$])(?:include|use)\\s*<([^>\\n]*)>")
        return pattern.matches(in: source as String, range: NSRange(location: 0, length: source.length))
            .map { match in
                let range = match.range(at: 1)
                return Reference(path: original.substring(with: range), range: range, statement: match.range)
            }
    }

    /// The program with comments and the insides of strings turned to spaces, each
    /// unit keeping its place.
    private static func blanked(_ source: [UInt16]) -> [UInt16] {
        let (quote, slash, star, backslash, newline, space):
            (UInt16, UInt16, UInt16, UInt16, UInt16, UInt16) =
                (0x22, 0x2F, 0x2A, 0x5C, 0x0A, 0x20)
        var code = source
        var index = 0
        func blank(_ position: Int) {
            if code[position] != newline { code[position] = space }
        }
        while index < code.count {
            let next = index + 1 < code.count ? code[index + 1] : space
            if code[index] == quote {
                index += 1
                while index < code.count, code[index] != quote {
                    if code[index] == backslash, index + 1 < code.count {
                        blank(index)
                        index += 1
                    }
                    blank(index)
                    index += 1
                }
                index += 1
            } else if code[index] == slash, next == slash {
                while index < code.count, code[index] != newline {
                    blank(index)
                    index += 1
                }
            } else if code[index] == slash, next == star {
                var end = index + 2
                while end + 1 < code.count, !(code[end] == star && code[end + 1] == slash) { end += 1 }
                end = min(end + 2, code.count)
                for position in index..<end { blank(position) }
                index = end
            } else if code[index] == 0x3C {
                // A path in brackets may hold `//`, which starts no comment there.
                var end = index + 1
                while end < code.count, code[end] != 0x3E, code[end] != newline { end += 1 }
                index = end < code.count && code[end] == 0x3E ? end + 1 : index + 1
            } else {
                index += 1
            }
        }
        return code
    }
}
