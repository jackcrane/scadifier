import Foundation

/// What one `echo()` printed, matched back to the call where possible.
nonisolated struct LogEntry: Sendable, Equatable {
    struct Value: Sendable, Equatable {
        enum Kind: Sendable {
            case string
            case number
            /// `true`, `false` and `undef`.
            case keyword
            /// A vector, a range or anything else.
            case other
        }

        /// What the value is of: a name or the expression it was written as.
        var label: String?
        /// A string comes without its quotes.
        var text: String
        var kind: Kind
    }

    /// One-based; `nil` when the call is not known.
    var line: Int?
    /// Which `echo` of the file it is, counting from its start.
    var number: Int?
    var values: [Value]

    /// The entry as plain text, for copying.
    var plainText: String {
        values.map { value in value.label.map { "\($0): \(value.text)" } ?? value.text }
            .joined(separator: ", ")
    }

    /// Reads what followed `ECHO: ` from a program made by `EchoInstrumentation`.
    init(_ printed: String, calls: [EchoInstrumentation.Call]) {
        var parts = Self.split(printed)
        var call: EchoInstrumentation.Call?
        let tag = "\(EchoInstrumentation.marker) = "
        if let first = parts.first, first.hasPrefix(tag), let found = Int(first.dropFirst(tag.count)),
            calls.indices.contains(found)
        {
            call = calls[found]
            number = found
            parts.removeFirst()
        }
        // Names are only trusted if what was printed splits as the call was written.
        let written = call?.arguments.count == parts.count ? call?.arguments : nil
        line = call?.line

        var values: [Value] = []
        /// A string written in the call just before a value, which names it.
        var caption: String?
        for (index, part) in parts.enumerated() {
            let argument = written?[index]
            let named = Self.named(part)
            var text = named?.value ?? part
            let kind = Self.kind(of: text)
            if kind == .string { text = String(text.dropFirst().dropLast()) }
            // A literal string names what follows it, unless that has a name of its own.
            // The string after a caption is the value, so strings pair off.
            if caption == nil, named == nil, kind == .string, argument?.hasPrefix("\"") == true,
                index + 1 < parts.count, Self.named(parts[index + 1]) == nil
            {
                caption = text.trimmingCharacters(in: CharacterSet(charactersIn: " :="))
                continue
            }
            let label = named?.name ?? caption ?? argument.flatMap { Self.isExpression($0) ? $0 : nil }
            caption = nil
            values.append(Value(label: label, text: text, kind: kind))
        }
        self.values = values
    }

    /// Splits at the commas between arguments, not those in strings or vectors.
    private static func split(_ printed: String) -> [String] {
        var parts: [String] = []
        var part = ""
        var depth = 0
        var isQuoted = false
        for character in printed {
            if character == "\"" { isQuoted.toggle() }
            if !isQuoted {
                if "([{".contains(character) { depth += 1 }
                if ")]}".contains(character) { depth -= 1 }
                if character == ",", depth == 0 {
                    parts.append(part)
                    part = ""
                    continue
                }
            }
            part.append(character)
        }
        parts.append(part)
        return parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The two sides of `name = value`, as a named argument prints.
    private static func named(_ part: String) -> (name: String, value: String)? {
        guard let equals = part.range(of: " = ") else { return nil }
        let name = part[..<equals.lowerBound]
        guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" })
        else { return nil }
        return (String(name), String(part[equals.upperBound...]))
    }

    private static func kind(of text: String) -> Value.Kind {
        if text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\"") { return .string }
        if ["true", "false", "undef"].contains(text) { return .keyword }
        if Double(text) != nil { return .number }
        return .other
    }

    /// Whether naming a value after this says more than the value does.
    private static func isExpression(_ argument: String) -> Bool {
        // `str(…)` is how a message is put together, not a thing with a name.
        guard kind(of: argument) == .other, !argument.hasPrefix("str(") else { return false }
        // A vector of literals says nothing either.
        return argument.contains { $0.isLetter || $0 == "$" }
    }
}
