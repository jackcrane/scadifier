import AppKit

/// Which folds exist and which are collapsed. Collapsed text stays in the document;
/// as the layout manager's delegate this simply gives it no space on screen.
final class FoldingController: NSObject, NSLayoutManagerDelegate {
    static let placeholderWidth: CGFloat = 26

    /// Folds the syntax tree offers, keyed by the line carrying their control.
    private(set) var available: [Int: FoldRange] = [:]
    /// Hidden ranges, sorted and possibly nested.
    private(set) var collapsed: [NSRange] = []

    func setAvailable(_ folds: [FoldRange]) {
        available = Dictionary(folds.map { ($0.line, $0) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: State

    /// The outermost collapsed range containing the character at `index`.
    func hiddenRange(containing index: Int) -> NSRange? {
        for range in collapsed {
            if range.location > index { break }
            if index < NSMaxRange(range) { return range }
        }
        return nil
    }

    func isCollapsed(_ range: NSRange) -> Bool {
        collapsed.contains(range)
    }

    func collapse(_ range: NSRange) {
        guard !collapsed.contains(range) else { return }
        collapsed.append(range)
        collapsed.sort { ($0.location, -$0.length) < ($1.location, -$1.length) }
    }

    func expand(_ range: NSRange) {
        collapsed.removeAll { $0 == range }
    }

    /// Carries state across an edit. Returns folds the edit broke open.
    func apply(_ edit: TextEdit) -> [NSRange] {
        var broken: [NSRange] = []
        collapsed = collapsed.compactMap { range in
            if let moved = edit.shift(range) { return moved }
            let length = max(0, range.length + edit.delta)
            let location = min(range.location, edit.range.location)
            broken.append(NSRange(location: location, length: max(length, edit.newLength)))
            return nil
        }
        // Line numbers go stale until the next parse; drop them rather than guess.
        return broken
    }

    // MARK: Layout

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties: UnsafePointer<NSLayoutManager.GlyphProperty>,
        characterIndexes: UnsafePointer<Int>,
        font: NSFont,
        forGlyphRange glyphRange: NSRange
    ) -> Int {
        guard !collapsed.isEmpty, let text = layoutManager.textStorage?.mutableString else { return 0 }
        var changed = false
        var adjusted = Array(UnsafeBufferPointer(start: properties, count: glyphRange.length))
        for offset in 0..<glyphRange.length {
            let index = characterIndexes[offset]
            guard let range = hiddenRange(containing: index) else { continue }
            changed = true
            if index == range.location {
                adjusted[offset] = .controlCharacter  // becomes the placeholder
            } else if text.character(at: index) != 0x0A {
                adjusted[offset] = .null
            }
        }
        guard changed else { return 0 }
        adjusted.withUnsafeBufferPointer {
            layoutManager.setGlyphs(
                glyphs,
                properties: $0.baseAddress!,
                characterIndexes: characterIndexes,
                font: font,
                forGlyphRange: glyphRange
            )
        }
        return glyphRange.length
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldUse action: NSLayoutManager.ControlCharacterAction,
        forControlCharacterAt index: Int
    ) -> NSLayoutManager.ControlCharacterAction {
        guard let range = hiddenRange(containing: index) else { return action }
        return index == range.location ? .whitespace : .zeroAdvancement
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        boundingBoxForControlGlyphAt glyphIndex: Int,
        for textContainer: NSTextContainer,
        proposedLineFragment proposedRect: NSRect,
        glyphPosition: NSPoint,
        characterIndex: Int
    ) -> NSRect {
        NSRect(
            x: glyphPosition.x,
            y: glyphPosition.y,
            width: Self.placeholderWidth,
            height: proposedRect.height
        )
    }
}
