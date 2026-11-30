import Foundation

/// OpenSCAD does not say where an `ECHO:` line came from, but it does print the
/// arguments back. So the checked copy of a program passes each `echo` its own
/// number as a first argument. No line moves, so diagnostics are unaffected.
nonisolated enum EchoInstrumentation {
    struct Call: Sendable, Equatable {
        /// One-based.
        var line: Int
        /// Each argument as written.
        var arguments: [String]
        /// From the `e` of `echo` past its closing parenthesis, in Unicode scalars.
        var range = 0..<0
    }

    static let marker = "__scad_echo"

    static func instrument(_ source: String) -> (source: String, calls: [Call]) {
        var scalars = Array(source.unicodeScalars)
        let code = blankingComments(scalars)
        var calls: [Call] = []
        var insertions: [(offset: Int, text: String)] = []
        var line = 1
        var word = ""
        var previousWord = ""
        var index = 0
        while index < code.count {
            let scalar = code[index]
            if isWord(scalar) {
                word.unicodeScalars.append(scalar)
                index += 1
                continue
            }
            if !word.isEmpty {
                var open = index
                while open < code.count, code[open].properties.isWhitespace { open += 1 }
                if word == "echo", open < code.count, code[open] == "(" {
                    // A program's own `echo` is not given an argument it never asked for.
                    if previousWord == "module" || previousWord == "function" { return (source, []) }
                    let (arguments, end) = arguments(in: code, after: open)
                    let tag = "\(marker)=\(calls.count)"
                    insertions.append((open + 1, arguments.isEmpty ? tag : tag + ", "))
                    let start = index - word.unicodeScalars.count
                    calls.append(Call(line: line, arguments: arguments, range: start..<end))
                }
                previousWord = word
                word = ""
            }
            if scalar == "\"" {
                let end = endOfString(in: code, from: index)
                line += code[index..<end].count { $0 == "\n" }
                index = end
                continue
            }
            if scalar == "\n" { line += 1 }
            index += 1
        }
        for insertion in insertions.reversed() {
            scalars.insert(contentsOf: insertion.text.unicodeScalars, at: insertion.offset)
        }
        return (String(String.UnicodeScalarView(scalars)), calls)
    }

    /// The number of the call written at `offset`, counted in Unicode scalars: the
    /// innermost, if one `echo` is inside another.
    static func call(at offset: Int, in source: String) -> Int? {
        instrument(source).calls.lastIndex { $0.range.contains(offset) }
    }

    private static func isWord(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isAlphabetic || ("0"..."9").contains(scalar) || scalar == "_" || scalar == "$"
    }

    /// Past the closing quote, or the end if there is none.
    private static func endOfString(in code: [Unicode.Scalar], from quote: Int) -> Int {
        var index = quote + 1
        while index < code.count {
            if code[index] == "\\" {
                index += 2
                continue
            }
            if code[index] == "\"" { return index + 1 }
            index += 1
        }
        return code.count
    }

    /// The same text with comments turned to spaces, newlines kept.
    private static func blankingComments(_ source: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var code = source
        var index = 0
        while index < code.count {
            let next = index + 1 < code.count ? code[index + 1] : " "
            if code[index] == "\"" {
                index = endOfString(in: code, from: index)
            } else if code[index] == "/", next == "/" {
                while index < code.count, code[index] != "\n" {
                    code[index] = " "
                    index += 1
                }
            } else if code[index] == "/", next == "*" {
                var end = index + 2
                while end + 1 < code.count, !(code[end] == "*" && code[end + 1] == "/") { end += 1 }
                end = min(end + 2, code.count)
                for blank in index..<end where code[blank] != "\n" { code[blank] = " " }
                index = end
            } else {
                index += 1
            }
        }
        return code
    }

    /// The arguments of the call whose parenthesis is at `open`, and where it ends.
    private static func arguments(in code: [Unicode.Scalar], after open: Int) -> ([String], end: Int) {
        var arguments: [String] = []
        var start = open + 1
        var index = start
        var depth = 0
        func take(upTo end: Int) {
            let text = String(String.UnicodeScalarView(code[start..<end]))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { arguments.append(text) }
        }
        while index < code.count {
            switch code[index] {
            case "\"":
                index = endOfString(in: code, from: index)
                continue
            case "(", "[", "{": depth += 1
            case ")", "]", "}":
                if depth == 0 {
                    take(upTo: index)
                    return (arguments, index + 1)
                }
                depth -= 1
            case "," where depth == 0:
                take(upTo: index)
                start = index + 1
            default: break
            }
            index += 1
        }
        take(upTo: code.count)
        return (arguments, code.count)
    }
}
