/// Adds or removes `//` on a run of lines.
nonisolated enum LineCommenter {
    private static let marker = "//"

    /// Uncomments if every line with text is commented; otherwise comments them
    /// all, with the markers in one column. Blank lines are left alone unless
    /// there is nothing else.
    static func toggle(_ lines: [String]) -> [String] {
        let isBlank = { (line: String) in line.allSatisfy(\.isWhitespace) }
        let written = lines.filter { !isBlank($0) }
        let isCommented = !written.isEmpty && written.allSatisfy { body(of: $0).hasPrefix(marker) }

        if isCommented {
            return lines.map { line in
                let rest = body(of: line)
                guard rest.hasPrefix(marker) else { return line }
                var text = rest.dropFirst(marker.count)
                if text.first == " " { text = text.dropFirst() }
                return String(line.prefix(line.count - rest.count)) + text
            }
        }
        let column = written.map { $0.count - body(of: $0).count }.min()
        return lines.map { line in
            if isBlank(line), !written.isEmpty { return line }
            let at = column ?? line.count
            return String(line.prefix(at)) + marker + " " + line.dropFirst(at)
        }
    }

    /// A line without its indentation.
    private static func body(of line: String) -> Substring {
        line.drop { $0 == " " || $0 == "\t" }
    }
}
