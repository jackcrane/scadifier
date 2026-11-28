import AppKit

/// A scaled overview of the whole file. Click or drag to move through it.
final class MinimapView: NSView {
    static let width: CGFloat = 80

    private static let rowHeight: CGFloat = 3
    private static let columnWidth: CGFloat = 1
    private static let inset: CGFloat = 6

    weak var editor: EditorController?

    private var content: [[OverviewRun]] = []
    /// Document lines that are on screen when scrolled to, i.e. not folded away.
    private var rows: [Int]?
    private var dragOffset: CGFloat = 0

    override var isFlipped: Bool { true }

    func setContent(_ lines: [[OverviewRun]]) {
        content = lines
        invalidateRows()
    }

    func invalidateRows() {
        rows = nil
        needsDisplay = true
    }

    private func visibleRows() -> [Int] {
        if let rows { return rows }
        guard let editor else { return [] }
        let result = (0..<editor.lines.lineCount).filter {
            editor.folding.hiddenRange(containing: editor.lines.start(ofLine: $0) - 1) == nil
        }
        rows = result
        return result
    }

    /// How far the overview itself is scrolled when it is taller than the view.
    private func scrollOffset(rowCount: Int) -> CGFloat {
        guard let clip = editor?.scrollView.contentView, let document = editor?.textView else { return 0 }
        let overflow = CGFloat(rowCount) * Self.rowHeight - bounds.height
        let scrollable = document.frame.height - clip.bounds.height
        guard overflow > 0, scrollable > 0 else { return 0 }
        return overflow * min(1, max(0, clip.bounds.minY / scrollable))
    }

    private func row(forLine line: Int, in rows: [Int]) -> Int {
        var low = 0
        var high = rows.count
        while low < high {
            let mid = (low + high) / 2
            if rows[mid] < line { low = mid + 1 } else { high = mid }
        }
        return low
    }

    private func viewportRect(rows: [Int], offset: CGFloat) -> NSRect {
        guard let editor else { return .zero }
        let range = editor.visibleLineRange()
        let top = CGFloat(row(forLine: range.lowerBound, in: rows)) * Self.rowHeight - offset
        let bottom = CGFloat(row(forLine: range.upperBound, in: rows)) * Self.rowHeight - offset
        return NSRect(
            x: 0,
            y: top,
            width: bounds.width,
            height: max(Self.rowHeight, bottom - top + Self.rowHeight)
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let editor else { return }
        let theme = editor.theme
        let rows = visibleRows()
        let offset = scrollOffset(rowCount: rows.count)
        theme.minimapViewport.nsColor.setFill()
        viewportRect(rows: rows, offset: offset).fill(using: .sourceOver)

        let first = max(0, Int(offset / Self.rowHeight))
        let last = min(rows.count, Int((offset + bounds.height) / Self.rowHeight) + 1)
        guard first < last else { return }

        var colors: [TokenKind?: NSColor] = [:]
        for index in first..<last where rows[index] < content.count {
            let y = CGFloat(index) * Self.rowHeight - offset
            for run in content[rows[index]] {
                let color =
                    colors[run.kind]
                    ?? (run.kind.map { theme.color(for: $0) } ?? theme.text).nsColor.withAlphaComponent(0.65)
                colors[run.kind] = color
                color.setFill()
                let x = Self.inset + CGFloat(run.column) * Self.columnWidth
                guard x < bounds.width - 4 else { break }
                NSRect(
                    x: x,
                    y: y,
                    width: min(CGFloat(run.length) * Self.columnWidth, bounds.width - 4 - x),
                    height: Self.rowHeight - 1
                ).fill(using: .sourceOver)
            }
        }

        // Diagnostic markers: a bar on the right edge and a tint across the line.
        for (line, severity) in editor.worstSeverityByVisibleLine() {
            let index = row(forLine: line, in: rows)
            guard index >= first, index < last else { continue }
            let color = (severity == .error ? theme.error : theme.warning).nsColor
            let y = CGFloat(index) * Self.rowHeight - offset
            color.withAlphaComponent(0.22).setFill()
            NSRect(x: 0, y: y - 0.5, width: bounds.width, height: Self.rowHeight).fill(using: .sourceOver)
            color.setFill()
            NSRect(x: bounds.width - 4, y: y - 1, width: 4, height: Self.rowHeight + 1).fill()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let y = convert(event.locationInWindow, from: nil).y
        let rows = visibleRows()
        let viewport = viewportRect(rows: rows, offset: scrollOffset(rowCount: rows.count))
        editor?.dismissPopups()
        if y >= viewport.minY, y <= viewport.maxY {
            dragOffset = y - viewport.midY  // grab the box where it was clicked
        } else {
            dragOffset = 0
            scroll(toY: y, rows: rows)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        scroll(toY: convert(event.locationInWindow, from: nil).y - dragOffset, rows: visibleRows())
    }

    /// Centers the editor on the line under `y`.
    private func scroll(toY y: CGFloat, rows: [Int]) {
        guard let editor, !rows.isEmpty else { return }
        let total = CGFloat(rows.count) * Self.rowHeight
        let index: Int
        if total > bounds.height {
            // The overview scrolls with the document, so map the pointer proportionally.
            let fraction = min(1, max(0, y / bounds.height))
            index = Int(fraction * CGFloat(rows.count - 1))
        } else {
            index = max(0, min(rows.count - 1, Int(y / Self.rowHeight)))
        }
        editor.center(line: rows[index])
    }

    override func scrollWheel(with event: NSEvent) {
        editor?.scrollView.scrollWheel(with: event)
    }

    override func viewDidChangeEffectiveAppearance() {
        needsDisplay = true
    }
}
