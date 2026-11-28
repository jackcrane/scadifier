import AppKit
import Testing

@testable import Scadifier

/// Drives a real editor in an off-screen window.
@MainActor
final class EditorHarness {
    let editor: EditorController
    let window: NSWindow

    init(_ text: String = "", compiler: (any CompilerBackend)? = nil) {
        editor = EditorController(text: text, compiler: compiler)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = editor.view
        // Popups only appear over a window that is on screen; keep it out of sight.
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
        window.layoutIfNeeded()
        window.makeFirstResponder(editor.textView)
        editor.compilerDebounce = .milliseconds(50)
    }

    var text: String { editor.text }
    var caret: Int { editor.textView.selectedRange().location }

    func place(_ location: Int) {
        editor.textView.setSelectedRange(NSRange(location: location, length: 0))
    }

    func type(_ string: String) {
        for character in string {
            if character == "\n" {
                editor.textView.insertNewline(nil)
            } else {
                editor.textView.insertText(
                    String(character),
                    replacementRange: NSRange(location: NSNotFound, length: 0)
                )
            }
            settle()
        }
    }

    /// Lets the parser finish and its results arrive.
    func settle() {
        editor.waitForSyntax()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
    }

    func wait(_ seconds: Double = 0.5, until condition: () -> Bool = { false }) async throws {
        let end = Date(timeIntervalSinceNow: seconds)
        while !condition(), Date() < end {
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    func snapshot(_ name: String) {
        guard let directory = ProcessInfo.processInfo.environment["SCADIFIER_SNAPSHOTS"],
            let view = window.contentView,
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?
            .write(to: URL.temporaryDirectory.appendingPathComponent("\(directory)-\(name).png"))
    }
}

nonisolated private struct StubCompiler: CompilerBackend {
    var name: String { "Stub" }

    /// Warns about every line containing `bad`, slowly if the text says `slow`.
    @concurrent
    func check(source: String, directory: URL?) async throws -> [CompilerDiagnostic] {
        if source.contains("slow") { try await Task.sleep(for: .milliseconds(300)) }
        return source.components(separatedBy: "\n").enumerated().compactMap { index, line in
            line.contains("bad")
                ? CompilerDiagnostic(line: index + 1, severity: .warning, message: "bad line") : nil
        }
    }
}

@MainActor
@Suite(.serialized)
struct EditorControllerTests {
    @Test func typingBuildsPairedAndIndentedCode() {
        let harness = EditorHarness()
        harness.type("module m() {\n")
        #expect(harness.text == "module m() {\n    \n}")
        harness.type("cube([1,2,3]);")
        #expect(harness.text == "module m() {\n    cube([1,2,3]);\n}")
        harness.type("\ntranslate([0,0,1])\nsphere(r = 2);\nx = \"a\";")
        #expect(
            harness.text
                == "module m() {\n    cube([1,2,3]);\n    translate([0,0,1])\n        sphere(r = 2);\n    x = \"a\";\n}"
        )
    }

    @Test func backspaceRemovesEmptyPairsAndIndentLevels() {
        let harness = EditorHarness()
        harness.type("a(")
        #expect(harness.text == "a()")
        harness.editor.textView.deleteBackward(nil)
        #expect(harness.text == "a")
        harness.editor.setText("        ")
        harness.place(8)
        harness.editor.textView.deleteBackward(nil)
        #expect(harness.text == "    ")
    }

    @Test func tabIndentsAndOutdentsSelections() {
        let harness = EditorHarness("a();\nb();\n")
        harness.editor.textView.setSelectedRange(NSRange(location: 0, length: 9))
        harness.editor.textView.insertTab(nil)
        #expect(harness.text == "    a();\n    b();\n")
        harness.editor.textView.insertBacktab(nil)
        #expect(harness.text == "a();\nb();\n")
    }

    @Test func closingBraceDedents() {
        let harness = EditorHarness("{\n    a();\n    ")
        harness.settle()
        harness.place(harness.text.utf16.count)
        harness.type("}")
        #expect(harness.text == "{\n    a();\n}")
    }

    @Test func highlightsAndSyntaxErrorsArrive() async throws {
        let harness = EditorHarness("cube(1);\n")
        try await harness.wait(2) { color(harness, at: 0) != nil }
        #expect(rgb(color(harness, at: 0)) == rgb(harness.editor.theme.color(for: .builtinModule).nsColor))
        #expect(harness.editor.syntaxDiagnostics.isEmpty)
        harness.place(7)
        harness.editor.textView.deleteBackward(nil)
        try await harness.wait(2) { !harness.editor.syntaxDiagnostics.isEmpty }
        #expect(harness.editor.status.errorCount == 1)
        harness.type(")")
        try await harness.wait(2) { harness.editor.syntaxDiagnostics.isEmpty }
        #expect(harness.editor.status.errorCount == 0)
    }

    private func rgb(_ color: NSColor?) -> [CGFloat] {
        guard let color = color?.usingColorSpace(.sRGB) else { return [] }
        return [color.redComponent, color.greenComponent, color.blueComponent]
    }

    private func color(_ harness: EditorHarness, at index: Int) -> NSColor? {
        harness.editor.textView.layoutManager?
            .temporaryAttribute(.foregroundColor, atCharacterIndex: index, effectiveRange: nil) as? NSColor
    }

    @Test func foldingHidesLinesAndEditingNearAFoldOpensIt() async throws {
        let source = "module m() {\n    a();\n    b();\n}\nc();\n"
        let harness = EditorHarness(source)
        try await harness.wait(2) { harness.editor.fold(onLine: 0) != nil }
        #expect(harness.editor.visibleLines().map(\.line) == [0, 1, 2, 3, 4, 5])
        harness.snapshot("unfolded")

        harness.editor.toggleFold(onLine: 0)
        let rows = harness.editor.visibleLines()
        #expect(rows.map(\.line) == [0, 4, 5])
        #expect(rows[1].rect.minY - rows[0].rect.minY == harness.editor.theme.lineHeight)
        harness.snapshot("folded")

        // Arrowing right from the opening brace steps over the fold.
        harness.place(12)
        harness.editor.textView.moveRight(nil)
        #expect(harness.caret == source.utf16.count - 7)
        // Backspace there would delete hidden text, so it opens the fold instead.
        harness.editor.textView.deleteBackward(nil)
        #expect(harness.text == source)
        #expect(harness.editor.folding.collapsed.isEmpty)
        #expect(harness.editor.visibleLines().count == 6)
    }

    @Test func foldSurvivesEditsElsewhere() async throws {
        let harness = EditorHarness("a();\n{\n    b();\n}\n")
        try await harness.wait(2) { harness.editor.fold(onLine: 1) != nil }
        harness.editor.toggleFold(onLine: 1)
        harness.place(0)
        harness.type("x = 1;\n")
        #expect(harness.editor.folding.collapsed.count == 1)
        #expect(harness.editor.visibleLines().map(\.line) == [0, 1, 2, 5])
    }

    @Test func completionAppearsAndAccepts() async throws {
        let harness = EditorHarness()
        let panel = harness.editor.completionPanel
        harness.type("cyl")
        try await harness.wait(2) { panel.isVisible }
        #expect(panel.model.selected?.name == "cylinder")
        harness.editor.textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        #expect(harness.text == "cylinder()")
        #expect(harness.caret == 9)
        // Parameter help takes over inside the parentheses.
        try await harness.wait(2) { panel.isVisible && panel.model.isHelpOnly }
        #expect(panel.model.selected?.name == "cylinder")
        harness.type("h = 10, r = 2")
        try await harness.wait(0.3)
        #expect(panel.isVisible && panel.model.isHelpOnly)
        harness.type(")")
        #expect(harness.text == "cylinder(h = 10, r = 2)")
        try await harness.wait(2) { !panel.isVisible }
        #expect(!panel.isVisible)
    }

    @Test func panelStaysWhenTheNameIsFullyTyped() async throws {
        let harness = EditorHarness()
        let panel = harness.editor.completionPanel
        harness.type("sphere")
        try await harness.wait(0.4)
        #expect(panel.isVisible)
        #expect(panel.model.selected?.name == "sphere")
        harness.type("(")
        try await harness.wait(2) { panel.model.isHelpOnly }
        #expect(panel.isVisible && panel.model.selected?.name == "sphere")
        harness.editor.textView.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(!panel.isVisible)
        harness.type("r")
        try await harness.wait(0.3)
        #expect(!panel.isVisible, "help stays dismissed within the same call")
    }

    @Test func lineBandMovesWhileTheButtonIsStillDown() throws {
        let harness = EditorHarness("a();\nb();\nc();\n")
        harness.settle()
        let textView = harness.editor.textView
        let box = harness.editor.rect(forCharacterAt: 11)!
        let target = textView.convert(NSPoint(x: box.minX + 1, y: box.midY), to: nil)
        func event(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(
                with: type,
                location: target,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: harness.window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: 1
            )!
        }
        var whilePressed: Int?
        nonisolated(unsafe) let release = event(.leftMouseUp)  // used only on the main thread
        let timer = Timer(timeInterval: 0.05, repeats: false) { _ in
            MainActor.assumeIsolated {
                whilePressed = harness.editor.lines.line(at: harness.editor.highlightedCaret)
                NSApp.postEvent(release, atStart: false)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        textView.mouseDown(with: event(.leftMouseDown))
        timer.invalidate()
        #expect(whilePressed == 2)
        #expect(harness.editor.pressedCaret == nil)
    }

    @Test func textRunsUnderTheMinimap() {
        let harness = EditorHarness("a();")
        #expect(!harness.editor.minimap.isHidden)
        #expect(harness.editor.scrollView.frame.maxX == harness.editor.view.bounds.maxX)
        #expect(harness.editor.minimap.frame.intersects(harness.editor.scrollView.frame))
    }

    private func click(_ view: NSView, at point: NSPoint, in window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: view.convert(point, to: nil),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        )!
    }

    @Test func clickingTheMinimapReachesItAndScrolls() async throws {
        let harness = EditorHarness(String(repeating: "cube(1);\n", count: 600))
        try await harness.wait(0.5)
        let minimap = harness.editor.minimap
        let point = NSPoint(x: minimap.bounds.midX, y: minimap.bounds.height - 20)
        let content = harness.window.contentView!
        #expect(
            content.hitTest(content.superview!.convert(minimap.convert(point, to: nil), from: nil))
                === minimap
        )
        #expect(harness.editor.visibleLineRange().lowerBound == 0)
        minimap.mouseDown(with: click(minimap, at: point, in: harness.window))
        #expect(harness.editor.visibleLineRange().lowerBound > 400)
    }

    @Test func gutterMarkerAndHoverShowTheMessage() async throws {
        let harness = EditorHarness("a();\nbad();\n", compiler: StubCompiler())
        try await harness.wait(2) { !harness.editor.compilerDiagnostics.isEmpty }
        // Popovers refuse to open for a window that is off every screen.
        harness.window.center()
        defer { harness.window.orderOut(nil) }
        let gutter = harness.editor.gutter
        let row = gutter.convert(harness.editor.visibleLines()[1].rect, from: harness.editor.textView)
        gutter.mouseDown(with: click(gutter, at: NSPoint(x: 6, y: row.midY), in: harness.window))
        #expect(harness.editor.diagnosticPopover.isShown)
        #expect(harness.editor.diagnosticPopover.shown.map(\.message) == ["bad line"])

        harness.editor.dismissPopups()
        let box = harness.editor.rect(forCharacterAt: 6)!
        harness.editor.hover(at: NSPoint(x: box.midX, y: box.midY))
        try await harness.wait(2) { harness.editor.diagnosticPopover.isShown }
        #expect(harness.editor.diagnosticPopover.isShown)
    }

    @Test func minimapFadesOnlyWhenTheCaretIsUnderIt() {
        let long = "x = [" + String(repeating: "1, ", count: 30) + "1];"
        let harness = EditorHarness("a();\n" + long + "\n")
        let wide = harness.editor.view.bounds.width
        let advance = (" " as NSString).size(withAttributes: [.font: harness.editor.theme.font]).width
        // A caret near the right edge of the text, where the minimap floats.
        let column = Int((wide - MinimapView.width / 2 - harness.editor.gutter.frame.width) / advance)
        harness.editor.setText("a();\n" + String(repeating: "x", count: column) + "\n")
        harness.place(5)
        #expect(harness.editor.minimap.alphaValue == 1)
        harness.place(5 + column)
        #expect(harness.editor.minimap.alphaValue < 1)
        harness.place(2)
        #expect(harness.editor.minimap.alphaValue == 1)
    }

    @Test func keywordsAreSemiboldWithoutMovingText() async throws {
        let harness = EditorHarness("module m() {}\n")
        func font(_ index: Int) -> NSFont? {
            harness.editor.textView.textStorage?.attribute(.font, at: index, effectiveRange: nil) as? NSFont
        }
        try await harness.wait(2) { font(0) == harness.editor.theme.emphasizedFont }
        #expect(font(0) == harness.editor.theme.emphasizedFont)
        #expect(font(7) == harness.editor.theme.font)
        #expect(harness.editor.textView.undoManager?.canUndo == false)
    }

    @Test func completionNavigatesAndDismisses() async throws {
        let harness = EditorHarness()
        let panel = harness.editor.completionPanel
        harness.type("rot")
        try await harness.wait(2) { panel.isVisible }
        harness.editor.textView.doCommand(by: #selector(NSResponder.moveDown(_:)))
        #expect(panel.model.selected?.name == "rotate_extrude")
        harness.editor.textView.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(!panel.isVisible)
        #expect(harness.text == "rot")
    }

    @Test func noCompletionInCommentsOrStrings() async throws {
        for prefix in ["// ", "x = \""] {
            let harness = EditorHarness()
            harness.type(prefix + "cub")
            try await harness.wait(0.3)
            #expect(!harness.editor.completionPanel.isVisible, "\(prefix)")
        }
    }

    @Test func compilerResultsArePlacedAndStaleOnesDropped() async throws {
        let harness = EditorHarness("a();\nbad();\n", compiler: StubCompiler())
        try await harness.wait(2) { !harness.editor.compilerDiagnostics.isEmpty }
        #expect(harness.editor.compilerDiagnostics.first?.range == NSRange(location: 5, length: 6))
        #expect(harness.editor.status.warningCount == 1)

        // Existing marks move with the text until the next check.
        harness.place(0)
        harness.editor.textView.insertText("//\n", replacementRange: NSRange(location: 0, length: 0))
        #expect(harness.editor.compilerDiagnostics.first?.range.location == 8)

        // A slow check of old text must not overwrite results for newer text.
        harness.editor.setText("slow bad")
        try await harness.wait(0.15)
        harness.editor.setText("ok();")
        try await harness.wait(0.8)
        #expect(harness.editor.compilerDiagnostics.isEmpty)
        #expect(harness.editor.status.compiler == .finished)
    }

    @Test func appearanceChangesRecolor() async throws {
        let harness = EditorHarness(SampleDocument.text)
        try await harness.wait(1)
        harness.window.appearance = NSAppearance(named: .aqua)
        try await harness.wait(0.2)
        harness.snapshot("light")
        harness.window.appearance = NSAppearance(named: .darkAqua)
        try await harness.wait(0.2)
        harness.snapshot("dark")
    }

    @Test func wrappedLinesHangWithoutMovingTheCaret() {
        let harness = EditorHarness("    a();\n")
        harness.place(0)
        harness.type("xyz")
        #expect(harness.text == "xyz    a();\n")
        #expect(harness.caret == 3)
        func indent() -> CGFloat {
            let style = harness.editor.textView.textStorage?.attribute(
                .paragraphStyle,
                at: 0,
                effectiveRange: nil
            )
            return (style as? NSParagraphStyle)?.headIndent ?? 0
        }
        let plain = indent()
        harness.place(0)
        harness.type("  ")
        #expect(indent() > plain)
        #expect(harness.caret == 2)
    }

    @Test func undoRestoresTextAndKeepsStateConsistent() {
        let harness = EditorHarness("a();\n")
        harness.place(5)
        harness.type("cube(")
        while harness.editor.textView.undoManager?.canUndo == true {
            harness.editor.textView.undoManager?.undo()
        }
        #expect(harness.text == "a();\n")
        #expect(harness.editor.lines == LineIndex(harness.text.utf16))
    }
}
