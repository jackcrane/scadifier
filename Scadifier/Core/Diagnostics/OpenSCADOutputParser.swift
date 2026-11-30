import Foundation

/// Reads the `ERROR:` and `WARNING:` lines OpenSCAD prints, for example:
///
///     WARNING: Ignoring unknown module 'cubee' in file <stdin>, line 2
///     ERROR: Parser error: syntax error in file <stdin>, line 2
nonisolated enum OpenSCADOutputParser {
    /// - Parameter mainFile: the name OpenSCAD uses for the checked text.
    static func parse(_ output: String, mainFile: String = "<stdin>") -> [CompilerDiagnostic] {
        var result: [CompilerDiagnostic] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let severity: DiagnosticSeverity
            var message: Substring
            if let rest = strip(rawLine, "ERROR: ") {
                (severity, message) = (.error, rest)
            } else if let rest = strip(rawLine, "WARNING: ") ?? strip(rawLine, "DEPRECATED: ") {
                (severity, message) = (.warning, rest)
            } else {
                continue  // ECHO, TRACE, statistics.
            }

            var line: Int?
            var file: String?
            if let marker = message.range(of: " in file ", options: .backwards),
                let comma = message.range(
                    of: ", line ",
                    options: .backwards,
                    range: marker.upperBound..<message.endIndex
                ),
                let number = Int(message[comma.upperBound...].prefix(while: \.isNumber))
            {
                line = number
                let named = message[marker.upperBound..<comma.lowerBound]
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if !named.hasSuffix(mainFile) { file = named }
                message = message[..<marker.lowerBound]
            }
            let diagnostic = CompilerDiagnostic(
                line: line,
                severity: severity,
                message: String(message).trimmingCharacters(in: .whitespaces),
                otherFile: file
            )
            if !result.contains(diagnostic) { result.append(diagnostic) }
            if result.count >= 200 { break }  // a runaway loop can print millions
        }
        return result
    }

    /// What follows `ECHO: ` on each such line.
    static func echoes(in output: String) -> [String] {
        // The latest are kept: a long loop can print far more than can be read.
        output.split(whereSeparator: \.isNewline).compactMap { strip($0, "ECHO: ") }.suffix(1000)
            .map(String.init)
    }

    private static func strip(_ line: Substring, _ prefix: String) -> Substring? {
        line.hasPrefix(prefix) ? line.dropFirst(prefix.count) : nil
    }
}
