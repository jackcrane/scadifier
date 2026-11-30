import Foundation

/// What the editor shows after an `echo` that printed something.
nonisolated struct EchoBox: Sendable, Equatable {
    /// The `LogEntry.number` of the call.
    var number: Int
    /// The call in the text, in UTF-16 units.
    var range: NSRange
    var text: String

    /// A box for each call of `source` with an entry, in the order written.
    static func boxes(for entries: [LogEntry], in source: String) -> [EchoBox] {
        guard !entries.isEmpty else { return [] }
        let printed = Dictionary(grouping: entries) { $0.number }
        let scalars = source.unicodeScalars
        // Calls are in the order they start, so one walk finds where each does.
        var index = scalars.startIndex
        var scalar = 0
        var offset = 0
        return EchoInstrumentation.instrument(source).calls.enumerated().compactMap { number, call in
            while scalar < call.range.lowerBound {
                offset += scalars[index].utf16.count
                scalars.formIndex(after: &index)
                scalar += 1
            }
            guard let entries = printed[number], let first = entries.first else { return nil }
            // One call run many times has no single value to show.
            let text = entries.count > 1 ? "…" : first.values.map(\.text).joined(separator: ", ")
            guard !text.isEmpty else { return nil }
            var length = 0
            var end = index
            for _ in call.range where end < scalars.endIndex {
                length += scalars[end].utf16.count
                scalars.formIndex(after: &end)
            }
            return EchoBox(number: number, range: NSRange(location: offset, length: length), text: text)
        }
    }
}
