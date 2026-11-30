import AppKit
import Testing

@testable import Scadifier

@MainActor
@Suite(.quick(.seconds(5)), .serialized)
struct HighlightGutterTests {
    private static let source = "x = 1;\ncube(x);\n    sphere(1);\n"

    private func harness(_ text: String = source, compiler: (any CompilerBackend)? = nil) -> EditorHarness {
        let harness = EditorHarness(text, compiler: compiler)
        harness.settle()
        return harness
    }

    private func rendered(_ harness: EditorHarness) -> String {
        harness.editor.addingHighlights(to: harness.text)
    }

    @Test func togglingMarksTheRenderedTextOnly() {
        let harness = harness()
        var changes = 0
        harness.editor.onHighlightChange = { changes += 1 }
        #expect(!harness.editor.toggleHighlight(onLine: 0))
        #expect(harness.editor.toggleHighlight(onLine: 2))
        #expect(harness.editor.highlightedLines == [2])
        #expect(rendered(harness) == "x = 1;\ncube(x);\n    #sphere(1);\n")
        #expect(harness.text == Self.source)
        #expect(harness.editor.textView.undoManager?.canUndo == false)
        #expect(harness.editor.toggleHighlight(onLine: 2))
        #expect(harness.editor.highlightedLines.isEmpty)
        #expect(rendered(harness) == Self.source)
        #expect(changes == 2)
    }

    @Test func aMarkFollowsItsStatementThroughEdits() {
        let harness = harness()
        harness.editor.toggleHighlight(onLine: 1)
        harness.place(0)
        harness.type("// top\n")
        #expect(harness.editor.highlightedLines == [2])
        // Typing in front of the statement, on its own line.
        harness.place((harness.text as NSString).range(of: "cube").location)
        harness.type("  ")
        #expect(rendered(harness) == "// top\nx = 1;\n  #cube(x);\n    sphere(1);\n")
    }

    @Test func replacingTheStartOfAStatementKeepsItsMark() {
        let harness = harness()
        harness.editor.toggleHighlight(onLine: 1)
        harness.editor.textView.setSelectedRange((harness.text as NSString).range(of: "cube"))
        harness.type("square")
        #expect(rendered(harness) == "x = 1;\n#square(x);\n    sphere(1);\n")
    }

    @Test func deletingAStatementDropsItsMark() {
        let harness = harness()
        harness.editor.toggleHighlight(onLine: 1)
        harness.editor.textView.setSelectedRange((harness.text as NSString).range(of: "cube(x);\n"))
        harness.editor.textView.delete(nil)
        harness.settle()
        #expect(harness.editor.highlightedLines.isEmpty)
        #expect(rendered(harness) == "x = 1;\n    sphere(1);\n")
    }

    @Test func aCommentedOutStatementKeepsItsMarkForLater() {
        let harness = harness()
        harness.editor.toggleHighlight(onLine: 1)
        let start = (harness.text as NSString).range(of: "cube").location
        harness.place(start)
        harness.type("//")
        #expect(harness.editor.highlightedLines == [1])
        #expect(rendered(harness) == harness.text)
        harness.editor.textView.setSelectedRange(NSRange(location: start, length: 2))
        harness.editor.textView.delete(nil)
        harness.settle()
        #expect(rendered(harness) == "x = 1;\n#cube(x);\n    sphere(1);\n")
    }

    @Test func aNewDocumentStartsUnmarked() {
        let harness = harness()
        harness.editor.toggleHighlight(onLine: 1)
        harness.editor.setText(Self.source)
        #expect(harness.editor.highlightedLines.isEmpty)
    }

    private func event(
        _ type: NSEvent.EventType,
        x: CGFloat,
        line: Int,
        in harness: EditorHarness
    ) -> NSEvent {
        let gutter = harness.editor.gutter
        let row = gutter.convert(harness.editor.visibleLines()[line].rect, from: harness.editor.textView)
        return NSEvent.mouseEvent(
            with: type,
            location: gutter.convert(NSPoint(x: x, y: row.midY), to: nil),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: harness.window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        )!
    }

    private func click(x: CGFloat, line: Int, in harness: EditorHarness) {
        harness.editor.gutter.mouseDown(with: event(.leftMouseDown, x: x, line: line, in: harness))
    }

    /// A point on the line numbers.
    private func numbers(_ harness: EditorHarness) -> CGFloat {
        harness.editor.gutter.bounds.width - 22
    }

    @Test func clickingLeftOfTheNumberTogglesTheMark() {
        let harness = harness()
        click(x: 6, line: 1, in: harness)
        #expect(harness.editor.highlightedLines == [1])
        click(x: 6, line: 1, in: harness)
        #expect(harness.editor.highlightedLines.isEmpty)
    }

    @Test func clickingTheNumberSelectsTheLine() {
        let harness = harness()
        click(x: numbers(harness), line: 1, in: harness)
        let selected = (harness.text as NSString).substring(with: harness.editor.textView.selectedRange())
        #expect(selected.trimmingCharacters(in: .newlines) == "cube(x);")
        #expect(harness.editor.highlightedLines.isEmpty)
        // Nor does it clear a mark already there.
        click(x: 6, line: 1, in: harness)
        click(x: numbers(harness), line: 1, in: harness)
        #expect(harness.editor.highlightedLines == [1])
    }

    @Test func aLineWithADiagnosticCanStillBeMarked() async throws {
        let harness = harness("a();\nbad();\n", compiler: WarningCompiler())
        try await harness.wait(2) { !harness.editor.worstSeverityByVisibleLine().isEmpty }
        try #require(harness.editor.worstSeverityByVisibleLine()[1] != nil)
        click(x: 18, line: 1, in: harness)
        #expect(harness.editor.highlightedLines == [1])
        #expect(!harness.editor.diagnosticPopover.isShown)
    }

    @Test func theGutterWidensOnlyForLongerFiles() {
        let harness = harness("")
        func width(lines: Int) -> CGFloat {
            harness.editor.setText(String(repeating: "\n", count: lines - 1))
            return harness.editor.gutter.preferredWidth
        }
        #expect(width(lines: 1) == width(lines: 99))
        #expect(width(lines: 100) > width(lines: 99))
        #expect(width(lines: 100) == width(lines: 999))
        #expect(width(lines: 1000) > width(lines: 999))
    }

    /// The color drawn just inside the left of a line's tag.
    private func tagColor(line: Int, in harness: EditorHarness) throws -> NSColor {
        let gutter = harness.editor.gutter
        let row = gutter.convert(harness.editor.visibleLines()[line].rect, from: harness.editor.textView)
        let bitmap = try #require(gutter.bitmapImageRepForCachingDisplay(in: gutter.bounds))
        gutter.cacheDisplay(in: gutter.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / gutter.bounds.width
        let color = bitmap.colorAt(x: Int(4 * scale), y: Int(row.midY * scale))
        return try #require(color?.usingColorSpace(.sRGB))
    }

    @Test func hoveringPreviewsAFainterTag() throws {
        let harness = harness()
        harness.window.appearance = NSAppearance(named: .aqua)
        let gutter = harness.editor.gutter
        func hover(x: CGFloat, line: Int) {
            gutter.mouseMoved(with: event(.mouseMoved, x: x, line: line, in: harness))
        }
        func isOrange(_ color: NSColor) -> Bool { color.redComponent - color.blueComponent > 0.1 }

        hover(x: 6, line: 1)
        let preview = try tagColor(line: 1, in: harness)
        #expect(isOrange(preview))
        // Nothing to mark, and the number is not part of the target.
        hover(x: 6, line: 0)
        #expect(try !isOrange(tagColor(line: 0, in: harness)))
        hover(x: numbers(harness), line: 1)
        #expect(try !isOrange(tagColor(line: 1, in: harness)))

        harness.editor.toggleHighlight(onLine: 1)
        harness.editor.toggleHighlight(onLine: 2)
        let tag = try tagColor(line: 1, in: harness)
        #expect(tag.blueComponent < preview.blueComponent - 0.3)
        hover(x: 6, line: 2)
        harness.snapshot("tags")
        harness.editor.toggleHighlight(onLine: 2)
        harness.snapshot("preview")
    }
}

nonisolated private struct WarningCompiler: CompilerBackend {
    var name: String { "Stub" }

    @concurrent
    func check(source: String, directory: URL?) async throws -> CompilerReport {
        CompilerReport(diagnostics: [CompilerDiagnostic(line: 2, severity: .warning, message: "bad line")])
    }
}
