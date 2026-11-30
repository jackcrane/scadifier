import Foundation

/// A line of the Errors panel: a diagnostic of this file, or a compiler report
/// that could not be placed in it.
nonisolated struct Problem: Sendable, Equatable {
    var severity: DiagnosticSeverity
    var message: String
    var origin: DiagnosticOrigin
    /// Where it is in the editor's text; `nil` for one that is nowhere in it.
    var range: NSRange?
    /// One-based, in `file` if there is one and in the editor's text otherwise.
    var line: Int?
    var file: String?

    /// Those placed in the text come first, from the top down.
    static func list(_ diagnostics: [Diagnostic], unplaced: [CompilerDiagnostic], lines: LineIndex)
        -> [Problem]
    {
        let placed = diagnostics.sorted { $0.range.location < $1.range.location }.map {
            Problem(
                severity: $0.severity,
                message: $0.message,
                origin: $0.origin,
                range: $0.range,
                line: lines.line(at: $0.range.location) + 1
            )
        }
        return placed
            + unplaced.map {
                Problem(
                    severity: $0.severity,
                    message: $0.message,
                    origin: .compiler,
                    line: $0.line,
                    file: $0.otherFile
                )
            }
    }

    /// Where it is and what is wrong, as one line of text.
    var summary: String {
        let place = [file, line.map { "line \($0)" }].compactMap { $0 }.joined(separator: ", ")
        let kind = severity == .error ? "Error" : "Warning"
        return place.isEmpty ? "\(kind): \(message)" : "\(kind) (\(place)): \(message)"
    }

    /// What the assistant is asked, to have these put right.
    static func fixRequest(for problems: [Problem]) -> String {
        // A runaway file can have hundreds, mostly of one cause.
        let shown = 50
        var lines = [problems.count == 1 ? "Fix this problem:" : "Fix these problems:"]
        lines += problems.prefix(shown).map { "- \($0.summary)" }
        if problems.count > shown { lines.append("- and \(problems.count - shown) more") }
        return lines.joined(separator: "\n")
    }
}
