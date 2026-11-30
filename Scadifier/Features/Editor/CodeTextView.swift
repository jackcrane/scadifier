import AppKit

/// The text view: editing behaviors and the decorations drawn around the glyphs.
/// Colors and positions come from its `EditorController`.
final class CodeTextView: NSTextView {
    weak var editor: EditorController?

    // MARK: Drawing

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let editor else { return }
        let theme = editor.theme

        if editor.showsCurrentLine, let lineRect = editor.currentLineRect() {
            theme.currentLine.nsColor.setFill()
            NSRect(x: 0, y: lineRect.minY, width: bounds.width, height: lineRect.height).fill()
        }
        for offset in editor.bracketOffsets {
            guard let box = editor.rect(forCharacterAt: offset) else { continue }
            let path = NSBezierPath(roundedRect: box.insetBy(dx: -0.5, dy: 0.5), xRadius: 3, yRadius: 3)
            theme.bracketMatchBackground.nsColor.setFill()
            path.fill()
            theme.bracketMatchBorder.nsColor.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        editor?.drawFoldPlaceholders(in: dirtyRect)
        editor?.drawSquiggles(in: dirtyRect)
        editor?.drawEchoBoxes(in: dirtyRect)
    }

    override func setSelectedRanges(
        _ ranges: [NSValue],
        affinity: NSSelectionAffinity,
        stillSelecting: Bool
    ) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        needsDisplay = true  // the current-line band moves with the caret
        // Mid-drag nothing else announces the change, so repaint here.
        if stillSelecting, let editor {
            if selectedRange().length > 0 { editor.pressedCaret = nil }
            editor.refreshCurrentLine()
        }
    }

    // MARK: Typing

    override func insertText(_ string: Any, replacementRange: NSRange) {
        guard let editor, !hasMarkedText(), replacementRange.location == NSNotFound,
            let typed = string as? String, typed.utf16.count == 1
        else {
            super.insertText(string, replacementRange: replacementRange)
            return
        }
        let selection = selectedRange()
        let text = textStorage!.mutableString

        if let closer = typed.first, ")]}".contains(closer), selection.length == 0,
            !editor.autoClosers.contains(selection.location),
            let indent = editor.indenter.indentForCloser(closer, at: selection.location)
        {
            let start = text.lineRange(for: NSRange(location: selection.location, length: 0)).location
            super.insertText(
                indent + typed,
                replacementRange: NSRange(location: start, length: selection.location - start)
            )
            editor.userTyped(typed)
            return
        }

        let action = AutoPair.action(
            typing: typed,
            selection: selection,
            text: text,
            autoClosers: editor.autoClosers,
            inCommentOrString: editor.isInCommentOrString(selection.location)
        )
        switch action {
        case .insert:
            super.insertText(typed, replacementRange: replacementRange)
        case .insertPair(let pair):
            super.insertText(pair, replacementRange: replacementRange)
            setSelectedRange(NSRange(location: selection.location + 1, length: 0))
            editor.autoClosers.insert(selection.location + 1)
        case .overtype:
            editor.autoClosers.remove(selection.location)
            setSelectedRange(NSRange(location: selection.location + 1, length: 0))
        case .wrap(let opener, let closer):
            let selected = text.substring(with: selection)
            super.insertText(opener + selected + closer, replacementRange: replacementRange)
            setSelectedRange(NSRange(location: selection.location + 1, length: selection.length))
        }
        editor.userTyped(typed)
    }

    override func insertNewline(_ sender: Any?) {
        guard let editor, !hasMarkedText() else { return super.insertNewline(sender) }
        let selection = selectedRange()
        // Indent for the text as it will be once the selection is gone.
        if selection.length > 0 {
            super.insertText("", replacementRange: selection)
        }
        let caret = selectedRange().location
        let newline = editor.indenter.newline(at: caret)
        super.insertText(newline.insertion, replacementRange: NSRange(location: NSNotFound, length: 0))
        setSelectedRange(NSRange(location: caret + newline.caret, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    override func deleteBackward(_ sender: Any?) {
        guard let editor, !hasMarkedText(), selectedRange().length == 0 else {
            super.deleteBackward(sender)
            return
        }
        let caret = selectedRange().location
        let text = textStorage!.mutableString
        if AutoPair.deletesPair(text: text, caret: caret, autoClosers: editor.autoClosers) {
            super.insertText("", replacementRange: NSRange(location: caret - 1, length: 2))
        } else {
            // In leading whitespace, step back a whole indent level.
            let start = text.lineRange(for: NSRange(location: caret, length: 0)).location
            let before = text.substring(with: NSRange(location: start, length: caret - start))
            if !before.isEmpty, before.allSatisfy({ $0 == " " }) {
                let width = editor.tabSize
                let count = (before.count - 1) % width + 1
                super.insertText("", replacementRange: NSRange(location: caret - count, length: count))
            } else {
                super.deleteBackward(sender)
            }
        }
        editor.userDeleted()
    }

    override func insertTab(_ sender: Any?) {
        if selectedRange().length > 0 {
            shiftSelectedLines(outdent: false)
            return
        }
        let caret = selectedRange().location
        let start = textStorage!.mutableString.lineRange(for: NSRange(location: caret, length: 0)).location
        let width = (editor?.tabSize ?? TabSize.standard)
        super.insertText(
            String(repeating: " ", count: width - (caret - start) % width),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
    }

    override func insertBacktab(_ sender: Any?) {
        shiftSelectedLines(outdent: true)
    }

    // MARK: Line commands

    // Sent along the responder chain by the Editor menu.

    @objc func shiftLinesRight(_ sender: Any?) {
        shiftSelectedLines(outdent: false)
    }

    @objc func shiftLinesLeft(_ sender: Any?) {
        shiftSelectedLines(outdent: true)
    }

    @objc func toggleLineComment(_ sender: Any?) {
        rewriteSelectedLines(LineCommenter.toggle)
    }

    @objc func moveSelectedLinesUp(_ sender: Any?) {
        moveSelectedLines(down: false)
    }

    @objc func moveSelectedLinesDown(_ sender: Any?) {
        moveSelectedLines(down: true)
    }

    /// Swaps the lines the selection touches with the line above or below, as one
    /// undoable edit. A collapsed fold counts as part of its line and stays collapsed.
    private func moveSelectedLines(down: Bool) {
        guard let editor, !hasMarkedText() else { return }
        let text = textStorage!.mutableString
        let selection = selectedRange()
        let folds = editor.folding.collapsed
        let block = wholeLines(selection, folds: folds)
        let endsWithNewline = { (range: NSRange) in
            range.length > 0 && text.character(at: NSMaxRange(range) - 1) == 0x0A
        }
        // The last line has none below it unless the text ends with a newline.
        if down ? NSMaxRange(block) == text.length && !endsWithNewline(block) : block.location == 0 {
            return
        }
        let probe = NSRange(location: down ? NSMaxRange(block) : block.location - 1, length: 0)
        let neighbor = wholeLines(probe, folds: folds)

        let upper = down ? block : neighbor
        let lower = down ? neighbor : block
        let combined = NSUnionRange(upper, lower)
        var first = text.substring(with: lower)
        var second = text.substring(with: upper)
        // The newline stays between the two when the lower one is the last line.
        if !endsWithNewline(lower) {
            first += "\n"
            second = (second as NSString).substring(to: upper.length - 1)
        }

        let upperStart = combined.location + first.utf16.count
        let blockStart = down ? upperStart : combined.location
        let neighborStart = down ? combined.location : upperStart
        let moved = folds.filter { NSIntersectionRange($0, combined).length > 0 }.map { fold in
            let delta =
                NSLocationInRange(fold.location, block)
                ? blockStart - block.location : neighborStart - neighbor.location
            return NSRange(location: fold.location + delta, length: fold.length)
        }

        breakUndoCoalescing()
        super.insertText(first + second, replacementRange: combined)
        let location = blockStart + selection.location - block.location
        let length = min(selection.length, textStorage!.length - location)
        // Collapsing moves a selection that covers the fold, so select afterwards.
        moved.forEach(editor.collapse)
        setSelectedRange(NSRange(location: location, length: length))
        scrollRangeToVisible(selectedRange())
    }

    /// The lines `range` touches, extended over any collapsed fold they show.
    private func wholeLines(_ range: NSRange, folds: [NSRange]) -> NSRange {
        let text = textStorage!.mutableString
        var lines = text.lineRange(for: range)
        // A fold shares its row with the character after it, usually the closing brace.
        let rows = folds.map { fold in
            NSRange(location: fold.location, length: min(fold.length + 1, text.length - fold.location))
        }
        while let row = rows.first(where: {
            NSIntersectionRange($0, lines).length > 0 && NSUnionRange($0, lines) != lines
        }) {
            lines = text.lineRange(for: NSUnionRange(lines, row))
        }
        return lines
    }

    private func shiftSelectedLines(outdent: Bool) {
        let width = (editor?.tabSize ?? TabSize.standard)
        rewriteSelectedLines { lines in
            lines.map { line in
                if outdent {
                    if line.hasPrefix("\t") { return String(line.dropFirst()) }
                    return String(line.dropFirst(min(width, line.prefix { $0 == " " }.count)))
                }
                // A blank line among others stays blank; on its own it is indented.
                return line.isEmpty && lines.count > 1 ? line : TabSize.unit(width) + line
            }
        }
    }

    /// Replaces the lines the selection touches, as one undoable edit. A caret
    /// stays by the same text; a selection grows to cover the rewritten lines.
    private func rewriteSelectedLines(_ rewrite: ([String]) -> [String]) {
        guard !hasMarkedText() else { return }
        let text = textStorage!.mutableString
        let selection = selectedRange()
        let range = text.lineRange(for: selection)
        let original = text.substring(with: range)
        let endsWithNewline = original.hasSuffix("\n")
        var lines = original.components(separatedBy: "\n")
        if endsWithNewline { lines.removeLast() }

        let rewritten = rewrite(lines)
        let result = rewritten.joined(separator: "\n") + (endsWithNewline ? "\n" : "")
        guard result != original else { return }
        // Read before the edit: `text` is the live buffer.
        let firstDelta = rewritten[0].utf16.count - lines[0].utf16.count
        super.insertText(result, replacementRange: range)

        if selection.length == 0 {
            let end = range.location + rewritten[0].utf16.count
            let caret = min(end, max(range.location, selection.location + firstDelta))
            setSelectedRange(NSRange(location: caret, length: 0))
        } else {
            let length = result.utf16.count - (endsWithNewline ? 1 : 0)
            setSelectedRange(NSRange(location: range.location, length: length))
        }
    }

    // MARK: Completion and navigation

    /// Esc and Option-Esc ask AppKit to complete; show our list instead of its own.
    override func complete(_ sender: Any?) {
        editor?.requestCompletions(explicitly: true)
    }

    /// ⌘{, ⌘} and ⌘=. A menu item matches only one chord, and its shifted form is not
    /// matched reliably, so the shifted brackets are caught here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if window?.firstResponder === self, flags == [.command, .shift] {
            // With Command held, a key may report either the brace or the bracket.
            switch event.charactersIgnoringModifiers {
            case "{", "[":
                shiftLinesLeft(nil)
                return true
            case "}", "]":
                shiftLinesRight(nil)
                return true
            default:
                break
            }
        }
        // ⌘+ is on the same key as ⌘=, and is meant by it.
        if window?.firstResponder === self, flags == .command, event.charactersIgnoringModifiers == "=" {
            TextSize.change(by: 1)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .control,
            event.charactersIgnoringModifiers == " "
        {
            editor?.requestCompletions(explicitly: true)
            return
        }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        editor?.dismissPopups()
        if editor?.expandFold(at: point) == true { return }
        if editor?.revealLog(forBoxAt: point) == true { return }
        // ⌘- or ⌥-click on an `include` or `use` opens the file.
        let held = event.modifierFlags.intersection([.shift, .command, .option, .control])
        if event.clickCount == 1, held == .command || held == .option,
            editor?.openReference(at: point) == true
        {
            return
        }
        // ⌘-click on an `echo` goes to what it printed.
        if event.clickCount == 1,
            event.modifierFlags.intersection([.shift, .command, .option, .control]) == .command,
            editor?.revealLog(at: point) == true
        {
            return
        }
        // `super` tracks the pointer until release; move the line band before that.
        if let editor, event.clickCount == 1,
            event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty
        {
            editor.pressedCaret = characterIndexForInsertion(at: point)
            editor.refreshCurrentLine()
        }
        super.mouseDown(with: event)
        editor?.pressedCaret = nil
        editor?.refreshCurrentLine()
        editor?.updateMinimapVisibility()
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let point = convert(event.locationInWindow, from: nil)
        let held = event.modifierFlags.intersection([.shift, .command, .option, .control])
        // A hand where a click would go somewhere.
        if held == .command || held == .option, editor?.isReference(at: point) == true {
            NSCursor.pointingHand.set()
        }
        if editor?.isEchoBox(at: point) == true { NSCursor.pointingHand.set() }
        editor?.hover(at: point)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        editor?.hover(at: nil)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.userInfo?["scadifier"] != nil {
            removeTrackingArea(area)
        }
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self,
                userInfo: ["scadifier": true]
            )
        )
    }

    override func resignFirstResponder() -> Bool {
        editor?.dismissPopups()
        return super.resignFirstResponder()
    }
}
