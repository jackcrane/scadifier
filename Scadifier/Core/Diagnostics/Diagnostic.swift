import Foundation

nonisolated enum DiagnosticSeverity: Int, Sendable, Comparable {
    case warning
    case error

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

nonisolated enum DiagnosticOrigin: Sendable {
    case syntax
    case compiler
}

/// A problem shown at a range of the editor's text.
nonisolated struct Diagnostic: Sendable, Equatable {
    var range: NSRange
    var severity: DiagnosticSeverity
    var message: String
    var origin: DiagnosticOrigin
}

/// A problem as a compiler reports it: by line, if it names one at all.
nonisolated struct CompilerDiagnostic: Sendable, Equatable {
    /// One-based line in the compiled text; `nil` when the compiler gave none.
    var line: Int?
    var severity: DiagnosticSeverity
    var message: String
    /// The file named by the compiler when it is not the compiled text itself.
    var otherFile: String?
}

nonisolated enum DiagnosticPlacement {
    /// Anchors compiler reports to the text: the named symbol if the message quotes
    /// one that appears on the line, otherwise the line without its indentation.
    static func place(_ reports: [CompilerDiagnostic], in text: NSString, lines: LineIndex)
        -> [Diagnostic]
    {
        reports.compactMap { report in
            guard report.otherFile == nil, let number = report.line,
                number >= 1, number <= lines.lineCount
            else { return nil }
            var range = lines.contentRange(ofLine: number - 1)
            while range.length > 0, [0x20, 0x09].contains(text.character(at: range.location)) {
                range.location += 1
                range.length -= 1
            }
            if let name = quotedName(in: report.message),
                let found = wholeWord(name, in: text, within: range)
            {
                range = found
            }
            if range.length == 0 {  // an empty line: mark the character before it
                range = NSRange(location: max(0, range.location - 1), length: text.length > 0 ? 1 : 0)
            }
            return Diagnostic(
                range: range,
                severity: report.severity,
                message: report.message,
                origin: .compiler
            )
        }
    }

    static func quotedName(in message: String) -> String? {
        // Only messages that name an identifier; assertion text and the like do not.
        let markers = ["unknown variable ", "unknown module ", "unknown function ", "variable "]
        for marker in markers {
            guard let found = message.range(of: marker) else { continue }
            let rest = message[found.upperBound...]
            guard let quote = rest.first, quote == "'" || quote == "\"" else { continue }
            let name = rest.dropFirst().prefix { $0 != quote }
            if !name.isEmpty { return String(name) }
        }
        return nil
    }

    private static func wholeWord(_ word: String, in text: NSString, within range: NSRange) -> NSRange? {
        func isWordUnit(at index: Int) -> Bool {
            guard index >= 0, index < text.length,
                let scalar = UnicodeScalar(text.character(at: index))
            else { return false }
            return CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "$"
        }
        var search = range
        while search.length > 0 {
            let found = text.range(of: word, options: .literal, range: search)
            if found.location == NSNotFound { return nil }
            if !isWordUnit(at: found.location - 1), !isWordUnit(at: NSMaxRange(found)) {
                return found
            }
            search = NSRange(location: NSMaxRange(found), length: NSMaxRange(range) - NSMaxRange(found))
        }
        return nil
    }
}
