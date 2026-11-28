/// Finds what `#` or `%` marks, so it can be drawn on top of the model.
///
/// A mesh export forgets `#` and leaves `%` objects out; CSG output keeps both. That output is a
/// complete program with variables, modules and loops already expanded, one node
/// to a line:
///
///     multmatrix([[…]]) {
///     #	cylinder(…);
///     }
nonisolated enum ModifierProgram {
    enum Modifier: Character {
        /// `#`: part of the model, and shown over it.
        case highlight = "#"
        /// `%`: shown, but not part of the model.
        case background = "%"
    }

    /// Ancestors that move or reshape what is inside them. The rest, booleans above
    /// all, are dropped: a marked object shows even where it is subtracted away.
    private static let kept: Set<Substring> = [
        "multmatrix", "linear_extrude", "rotate_extrude", "offset", "projection", "resize", "roof",
    ]

    private struct Line {
        var modifiers: Substring
        /// The node without its modifiers or indentation.
        var text: Substring

        var opens: Bool { text.hasSuffix("{") }
        var closes: Bool { text == "}" }
        var name: Substring { text.prefix { $0 != "(" } }
    }

    /// A program drawing just the marked objects where they sit, or `nil` if the
    /// CSG output marks none. An object marked both ways counts as highlighted.
    static func program(fromCSG csg: String, marking modifier: Modifier) -> String? {
        let lines = csg.split(separator: "\n", omittingEmptySubsequences: false).map { raw in
            let modifiers = raw.prefix { "#%!*".contains($0) }
            let text = raw.dropFirst(modifiers.count).drop { $0 == "\t" || $0 == " " }
            return Line(modifiers: modifiers, text: text)
        }

        var result: [Substring] = []
        var ancestors: [Line] = []
        for (index, line) in lines.enumerated() {
            let isWanted =
                line.modifiers.contains(modifier.rawValue)
                && (modifier == .highlight || !line.modifiers.contains(Modifier.highlight.rawValue))
            if isWanted {
                let wrappers = ancestors.filter { kept.contains($0.name) }
                result += wrappers.map(\.text)
                var depth = 0
                for inner in lines[index...] {
                    result.append(inner.text)
                    if inner.opens { depth += 1 }
                    if inner.closes { depth -= 1 }
                    if depth <= 0 { break }
                }
                result += repeatElement("}", count: wrappers.count)
            }
            if line.opens {
                ancestors.append(line)
            } else if line.closes {
                _ = ancestors.popLast()
            }
        }
        return result.isEmpty ? nil : result.joined(separator: "\n") + "\n"
    }
}
