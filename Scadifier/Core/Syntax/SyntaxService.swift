import Foundation
import TreeSitter

/// A run of same-colored, non-blank characters on one line, for the minimap.
nonisolated struct OverviewRun: Sendable, Equatable {
    var column: Int
    var length: Int
    var kind: TokenKind?
}

/// A tree and the text version it was parsed from.
nonisolated struct SyntaxSnapshot: Sendable {
    var version: Int
    var tree: SyntaxTree
}

/// Decorations computed in the background for one text version.
nonisolated enum SyntaxResult: Sendable {
    case snapshot(SyntaxSnapshot)
    case highlights(version: Int, range: NSRange, spans: [HighlightSpan])
    case structure(
        version: Int,
        folds: [FoldRange],
        issues: [SyntaxIssue],
        outline: [OutlineItem],
        isBlank: Bool
    )
    case overview(version: Int, lines: [[OverviewRun]])
}

/// Parses and analyzes on a private serial queue, from its own copy of the text.
/// The main thread only ever sends it edits, so typing never waits on it.
nonisolated final class SyntaxService: @unchecked Sendable {
    private let queue = DispatchQueue(label: "scadifier.syntax", qos: .userInitiated)
    private let deliver: @MainActor @Sendable (SyntaxResult) -> Void

    private let lock = NSLock()
    private var latestVersion = 0

    // Confined to `queue`.
    private let parser = SyntaxTree.makeParser()
    private var text: [UInt16] = []
    private var lines = LineIndex()
    private var tree: SyntaxTree?
    private var version = 0
    private var tabSize = TabSize.standard
    private var viewport = NSRange(location: 0, length: 8_000)
    private var overviewWork: DispatchWorkItem?

    init(deliver: @escaping @MainActor @Sendable (SyntaxResult) -> Void) {
        self.deliver = deliver
    }

    deinit { ts_parser_delete(parser) }

    func reset(_ string: String, version: Int) {
        setLatest(version)
        queue.async {
            self.text = Array(string.utf16)
            self.lines = LineIndex(self.text)
            self.tree = nil
            self.version = version
            self.parseAndAnalyze()
        }
    }

    func apply(_ edit: TextEdit, replacement: [UInt16], version: Int) {
        setLatest(version)
        queue.async {
            let start = edit.range.location
            let oldEnd = NSMaxRange(edit.range)
            let startPoint = self.point(at: start)
            let oldEndPoint = self.point(at: oldEnd)

            self.text.replaceSubrange(start..<oldEnd, with: replacement)
            self.lines.replace(edit.range, with: replacement)
            self.version = version

            if let tree = self.tree {
                var input = TSInputEdit(
                    start_byte: UInt32(start * 2),
                    old_end_byte: UInt32(oldEnd * 2),
                    new_end_byte: UInt32((start + replacement.count) * 2),
                    start_point: startPoint,
                    old_end_point: oldEndPoint,
                    new_end_point: self.point(at: start + replacement.count)
                )
                ts_tree_edit(tree.pointer, &input)
            }
            self.parseAndAnalyze()
        }
    }

    /// How wide a tab is drawn in the overview.
    func setTabSize(_ size: Int) {
        queue.async {
            self.tabSize = size
            self.scheduleOverview()
        }
    }

    /// Re-highlights when the visible text changes without an edit, such as on scroll.
    func setViewport(_ range: NSRange) {
        queue.async {
            guard range != self.viewport else { return }
            self.viewport = range
            self.highlightViewport()
        }
    }

    /// Blocks until queued work is done. For tests.
    func waitUntilIdle() {
        queue.sync {}
    }

    private func setLatest(_ value: Int) {
        lock.withLock { latestVersion = value }
    }

    private var isSuperseded: Bool {
        lock.withLock { version != latestVersion }
    }

    private func point(at offset: Int) -> TSPoint {
        let line = lines.line(at: offset)
        return TSPoint(row: UInt32(line), column: UInt32((offset - lines.start(ofLine: line)) * 2))
    }

    private func send(_ result: SyntaxResult) {
        let deliver = deliver
        DispatchQueue.main.async {
            MainActor.assumeIsolated { deliver(result) }
        }
    }

    private func parseAndAnalyze() {
        let parsed = SyntaxTree.parse(text, reusing: tree, with: parser)
        tree = parsed
        // Newer edits are already queued: parse them before decorating.
        guard !isSuperseded else { return }

        send(.snapshot(SyntaxSnapshot(version: version, tree: parsed.copy())))
        highlightViewport()
        guard !isSuperseded else { return }
        send(
            .structure(
                version: version,
                folds: SyntaxAnalysis.folds(in: parsed, text: text, lines: lines),
                issues: SyntaxAnalysis.issues(in: parsed, lines: lines),
                outline: SyntaxOutline.outline(of: parsed, text: text),
                isBlank: text.allSatisfy { $0 == 0x20 || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D }
            )
        )
        scheduleOverview()
    }

    private func highlightViewport() {
        guard let tree, let query = HighlightQuery.shared else { return }
        let start = min(viewport.location, text.count)
        let range = NSRange(location: start, length: min(viewport.length, text.count - start))
        send(
            .highlights(
                version: version,
                range: range,
                spans: query.spans(in: tree, text: text, range: range)
            )
        )
    }

    static func overview(
        text: [UInt16],
        lines: LineIndex,
        spans: [HighlightSpan],
        tabSize: Int
    )
        -> [[OverviewRun]]
    {
        var kinds = [TokenKind?](repeating: nil, count: text.count)
        for span in spans {
            for index in span.range.location..<min(NSMaxRange(span.range), text.count) {
                kinds[index] = span.kind
            }
        }
        return (0..<lines.lineCount).map { line in
            var runs: [OverviewRun] = []
            var column = 0
            let range = lines.contentRange(ofLine: line)
            for index in range.location..<NSMaxRange(range) {
                let unit = text[index]
                if unit == 0x09 {
                    column += tabSize
                    continue
                }
                if unit != 0x20 {
                    if let last = runs.last, last.column + last.length == column, last.kind == kinds[index] {
                        runs[runs.count - 1].length += 1
                    } else {
                        runs.append(OverviewRun(column: column, length: 1, kind: kinds[index]))
                    }
                }
                column += 1
                if column > 200 { break }
            }
            return runs
        }
    }

    /// Whole-file colors for the minimap, computed once typing pauses.
    private func scheduleOverview() {
        overviewWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isSuperseded, let tree = self.tree,
                let query = HighlightQuery.shared
            else { return }
            let whole = NSRange(location: 0, length: self.text.count)
            let spans = query.spans(in: tree, text: self.text, range: whole)
            self.send(
                .overview(
                    version: self.version,
                    lines: Self.overview(
                        text: self.text,
                        lines: self.lines,
                        spans: spans,
                        tabSize: self.tabSize
                    )
                )
            )
        }
        overviewWork = work
        queue.asyncAfter(deadline: .now() + .milliseconds(200), execute: work)
    }
}
