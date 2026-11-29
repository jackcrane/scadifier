import AppKit

/// Line numbers, highlight tags, diagnostic markers and fold controls.
final class GutterView: NSView {
    weak var editor: EditorController?

    private static let markerWidth: CGFloat = 14
    /// Room between the diagnostic markers and the numbers, so that a line with a
    /// marker can still be clicked to highlight it.
    private static let highlightWidth: CGFloat = 10
    private static let foldWidth: CGFloat = 12
    /// Between the numbers and the fold controls.
    private static let foldGap: CGFloat = 5
    private static let tagColor = NSColor(srgbRed: 1, green: 0.4, blue: 0, alpha: 1)  // #ff6600

    /// Where the pointer is, while it is over the gutter.
    private var pointer: NSPoint?

    override var isFlipped: Bool { true }

    /// Width needed for the current number of lines.
    var preferredWidth: CGFloat {
        guard let editor else { return 0 }
        return Self.markerWidth + Self.highlightWidth + numberWidth(editor) + 3 + Self.foldGap
            + Self.foldWidth
    }

    /// Width of the column of line numbers.
    private func numberWidth(_ editor: EditorController) -> CGFloat {
        let digits = max(2, String(editor.lines.lineCount).count)
        let digit = ("0" as NSString).size(withAttributes: [.font: numberFont(editor)]).width
        return (CGFloat(digits) * digit).rounded(.up)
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
        let highlighted = editor.highlightedLines

        if editor.showsCurrentLine, let line = editor.currentLineRect() {
            let band = convert(line, from: editor.textView)
            theme.currentLine.nsColor.setFill()
            NSRect(x: 0, y: band.minY, width: bounds.width, height: band.height).fill()
        }

        for row in editor.visibleLines() {
            let rect = convert(row.rect, from: editor.textView)
            let isHighlighted = highlighted.contains(row.line)
            let color =
                isHighlighted
                ? NSColor.white
                : (row.line == currentLine ? theme.gutterActiveText : theme.gutterText).nsColor
            let label = "\(row.line + 1)" as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let size = label.size(withAttributes: attributes)
            let lineHeight = theme.lineHeight
            // Under the pointer, a faint tag shows what a click would add.
            let isOffered =
                !isHighlighted
                && pointer.map {
                    $0.y >= rect.minY && $0.y < rect.maxY
                        && togglesHighlight(at: $0, hasMarker: worst[row.line] != nil)
                } == true
                && editor.highlightableStart(onLine: row.line) != nil
            if isHighlighted || isOffered {
                drawTag(
                    inRow: rect.minY,
                    height: lineHeight,
                    // A diagnostic marker keeps its own place, clear of the tag.
                    hasMarker: worst[row.line] != nil,
                    font: font,
                    isPreview: !isHighlighted
                )
            }
            label.draw(
                at: NSPoint(
                    x: bounds.width - Self.foldWidth - Self.foldGap - size.width,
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

    /// An orange tag behind a line number, pointing at the line it highlights.
    private func drawTag(
        inRow top: CGFloat,
        height: CGFloat,
        hasMarker: Bool,
        font: NSFont,
        isPreview: Bool
    ) {
        let left = hasMarker ? Self.markerWidth + 1 : 2
        let right = bounds.width - Self.foldWidth - Self.foldGap + 6
        let frame = NSRect(x: left, y: top + 0.5, width: right - left, height: height - 1)
        let point: CGFloat = 5
        let radius: CGFloat = 4
        let path = NSBezierPath()
        path.move(to: NSPoint(x: frame.minX + radius, y: frame.minY))
        path.line(to: NSPoint(x: frame.maxX - point, y: frame.minY))
        path.line(to: NSPoint(x: frame.maxX, y: frame.midY))
        path.line(to: NSPoint(x: frame.maxX - point, y: frame.maxY))
        path.appendArc(
            from: NSPoint(x: frame.minX, y: frame.maxY),
            to: NSPoint(x: frame.minX, y: frame.minY),
            radius: radius
        )
        path.appendArc(
            from: NSPoint(x: frame.minX, y: frame.minY),
            to: NSPoint(x: frame.maxX, y: frame.minY),
            radius: radius
        )
        path.close()
        Self.tagColor.withAlphaComponent(isPreview ? 0.2 : 1).setFill()
        path.fill()
        if isPreview {
            // Clipped to the tag, so half of a 2pt stroke leaves a crisp 1pt border.
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            Self.tagColor.setStroke()
            path.lineWidth = 2
            path.stroke()
            NSGraphicsContext.restoreGraphicsState()
        }

        guard !hasMarker else { return }
        let hash = "#" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: font.pointSize, weight: .bold),
            .foregroundColor: isPreview ? Self.tagColor : .white,
        ]
        let size = hash.size(withAttributes: attributes)
        hash.draw(
            at: NSPoint(x: frame.minX + 5, y: top + (height - size.height) / 2),
            withAttributes: attributes
        )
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

    /// Whether a click here marks the line: left of the numbers, and clear of any
    /// diagnostic marker.
    private func togglesHighlight(at point: NSPoint, hasMarker: Bool) -> Bool {
        guard let editor else { return false }
        let numbers = bounds.width - Self.foldWidth - Self.foldGap - numberWidth(editor)
        return point.x < numbers && !(hasMarker && point.x <= Self.markerWidth)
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
        } else if !togglesHighlight(at: point, hasMarker: false) || !editor.toggleHighlight(onLine: row.line)
        {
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
        pointer = point
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        pointer = nil
        needsDisplay = true
    }
}
