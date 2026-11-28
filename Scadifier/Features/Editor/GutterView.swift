import AppKit

/// Line numbers, diagnostic markers and fold controls.
final class GutterView: NSView {
    weak var editor: EditorController?

    private static let markerWidth: CGFloat = 14
    private static let foldWidth: CGFloat = 12

    override var isFlipped: Bool { true }

    /// Width needed for the current number of lines.
    var preferredWidth: CGFloat {
        guard let editor else { return 0 }
        let digits = max(3, String(editor.lines.lineCount).count)
        let digit = ("0" as NSString).size(withAttributes: [.font: numberFont(editor)]).width
        return Self.markerWidth + (CGFloat(digits) * digit).rounded(.up) + 6 + Self.foldWidth
    }

    private func numberFont(_ editor: EditorController) -> NSFont {
        .monospacedDigitSystemFont(ofSize: editor.theme.fontSize - 2, weight: .regular)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let editor else { return }
        let theme = editor.theme
        theme.gutterBackground.nsColor.setFill()
        dirtyRect.fill()

        let currentLine = editor.lines.line(at: editor.highlightedCaret)
        let font = numberFont(editor)
        let worst = editor.worstSeverityByVisibleLine()

        if editor.showsCurrentLine, let line = editor.currentLineRect() {
            let band = convert(line, from: editor.textView)
            theme.currentLine.nsColor.setFill()
            NSRect(x: 0, y: band.minY, width: bounds.width, height: band.height).fill()
        }

        for row in editor.visibleLines() {
            let rect = convert(row.rect, from: editor.textView)
            let color = row.line == currentLine ? theme.gutterActiveText : theme.gutterText
            let label = "\(row.line + 1)" as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color.nsColor]
            let size = label.size(withAttributes: attributes)
            let lineHeight = theme.lineHeight
            label.draw(
                at: NSPoint(
                    x: bounds.width - Self.foldWidth - 3 - size.width,
                    y: rect.minY + (lineHeight - size.height) / 2
                ),
                withAttributes: attributes
            )

            if let severity = worst[row.line] {
                let name = severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill"
                let tint = severity == .error ? theme.error : theme.warning
                drawSymbol(
                    name,
                    color: tint.nsColor,
                    pointSize: 10,
                    center: NSPoint(x: Self.markerWidth / 2 + 1, y: rect.minY + lineHeight / 2)
                )
            }
            if let fold = editor.fold(onLine: row.line) {
                drawSymbol(
                    fold.isCollapsed ? "chevron.right" : "chevron.down",
                    color: (fold.isCollapsed ? theme.gutterActiveText : theme.foldControl).nsColor,
                    pointSize: 8,
                    center: NSPoint(x: bounds.width - Self.foldWidth / 2, y: rect.minY + lineHeight / 2)
                )
            }
        }
    }

    private func drawSymbol(_ name: String, color: NSColor, pointSize: CGFloat, center: NSPoint) {
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
            .applying(.init(paletteColors: [color]))
        guard
            let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)
        else { return }
        let size = image.size
        image.draw(
            in: NSRect(
                x: center.x - size.width / 2,
                y: center.y - size.height / 2,
                width: size.width,
                height: size.height
            ),
            from: .zero,
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: true,
            hints: nil
        )
    }

    private func row(at point: NSPoint) -> (line: Int, rect: NSRect)? {
        guard let editor else { return nil }
        return editor.visibleLines()
            .map { (line: $0.line, rect: convert($0.rect, from: editor.textView)) }
            .first { point.y >= $0.rect.minY && point.y < $0.rect.maxY }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let editor, let row = row(at: point) else { return }
        editor.dismissPopups()
        if point.x >= bounds.width - Self.foldWidth - 2 {
            editor.toggleFold(onLine: row.line)
        } else if point.x <= Self.markerWidth, editor.worstSeverityByVisibleLine()[row.line] != nil {
            // A popover only opens for a rectangle inside its view.
            let marker = NSRect(x: 0, y: row.rect.minY, width: Self.markerWidth, height: row.rect.height)
            editor.showDiagnostics(onLine: row.line, relativeTo: marker, of: self)
        } else {
            editor.selectLine(row.line)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self
            )
        )
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let messages = row(at: point).flatMap { row in
            point.x <= Self.markerWidth
                ? editor?.diagnostics(onVisibleLine: row.line).map(\.message).joined(separator: "\n")
                : nil
        }
        toolTip = messages?.isEmpty == false ? messages : nil
    }
}
