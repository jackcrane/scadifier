import AppKit
import Testing

@testable import Scadifier

@Suite(.quick)
struct LineCommenterTests {
    @Test func commentsInOneColumnAndSkipsBlankLines() {
        #expect(
            LineCommenter.toggle(["    a();", "", "        b();"])
                == ["    // a();", "", "    //     b();"]
        )
    }

    @Test func uncommentsOnlyWhenEveryWrittenLineIsCommented() {
        #expect(LineCommenter.toggle(["  // a", "", "  //b"]) == ["  a", "", "  b"])
        #expect(LineCommenter.toggle(["// a", "b"]) == ["// // a", "// b"])
    }

    @Test func startsACommentOnABlankLine() {
        #expect(LineCommenter.toggle([""]) == ["// "])
        #expect(LineCommenter.toggle(["    "]) == ["    // "])
    }

    @Test(arguments: [["a"], ["    a", "  b"], ["\tx = 1; // note"]])
    func togglingTwiceChangesNothing(_ lines: [String]) {
        #expect(LineCommenter.toggle(LineCommenter.toggle(lines)) == lines)
    }
}

@Suite(.quick(.seconds(2)))
@MainActor
struct LineCommandTests {
    @Test func followsTheTabSize() {
        let harness = EditorHarness("a")
        harness.editor.tabSize = 2
        harness.editor.textView.shiftLinesRight(nil)
        #expect(harness.text == "  a")
        harness.editor.textView.insertTab(nil)
        #expect(harness.text == "    a")
        harness.editor.textView.deleteBackward(nil)
        #expect(harness.text == "  a")
        #expect(EditorController(text: "").tabSize == 2)
    }

    @Test func shiftsTheCaretLine() {
        let harness = EditorHarness("a();\nb();\n")
        harness.place(7)
        harness.editor.textView.shiftLinesRight(nil)
        #expect(harness.text == "a();\n    b();\n")
        #expect(harness.caret == 11)
        harness.editor.textView.shiftLinesLeft(nil)
        #expect(harness.text == "a();\nb();\n")
        #expect(harness.caret == 7)
    }

    @Test func aCommandIsUndoneInOneStep() {
        let harness = EditorHarness("a\nb\nc")
        harness.editor.textView.setSelectedRange(NSRange(location: 0, length: 5))
        harness.editor.textView.toggleLineComment(nil)
        harness.editor.textView.undoManager?.undo()
        #expect(harness.text == "a\nb\nc")
    }

    @Test func commandsCoverEverySelectedLineOnly() {
        let harness = EditorHarness("a\nb\nc")
        harness.editor.textView.setSelectedRange(NSRange(location: 0, length: 4))
        harness.editor.textView.toggleLineComment(nil)
        #expect(harness.text == "// a\n// b\nc")
        harness.editor.textView.toggleLineComment(nil)
        harness.editor.textView.shiftLinesRight(nil)
        #expect(harness.text == "    a\n    b\nc")
    }

    /// An empty last line has no characters of its own.
    @Test(arguments: ["", "a\n"])
    func worksOnAnEmptyLastLine(_ text: String) {
        let harness = EditorHarness(text)
        let end = text.utf16.count
        harness.place(end)
        harness.editor.textView.shiftLinesLeft(nil)
        harness.editor.textView.insertBacktab(nil)
        #expect(harness.text == text)
        harness.editor.textView.shiftLinesRight(nil)
        #expect(harness.text == text + "    ")
        #expect(harness.caret == end + 4)
        harness.editor.textView.shiftLinesLeft(nil)
        harness.editor.textView.toggleLineComment(nil)
        #expect(harness.text == text + "// ")
        #expect(harness.caret == end + 3)
    }
}

@Suite(.quick(.seconds(3)), .serialized)
@MainActor
struct MoveLineTests {
    private func select(_ harness: EditorHarness, _ location: Int, _ length: Int) {
        harness.editor.textView.setSelectedRange(NSRange(location: location, length: length))
    }

    @Test func movesTheCaretLineAndTheCaretWithIt() {
        let harness = EditorHarness("aa\nbb\ncc\n")
        harness.place(4)
        harness.editor.textView.moveSelectedLinesUp(nil)
        #expect(harness.text == "bb\naa\ncc\n")
        #expect(harness.caret == 1)
        harness.editor.textView.moveSelectedLinesDown(nil)
        #expect(harness.text == "aa\nbb\ncc\n")
        #expect(harness.caret == 4)
    }

    @Test func movesEverySelectedLineAndKeepsTheSelection() {
        let harness = EditorHarness("a\nbb\ncc\nd\n")
        select(harness, 3, 3)
        harness.editor.textView.moveSelectedLinesDown(nil)
        #expect(harness.text == "a\nd\nbb\ncc\n")
        #expect(harness.editor.textView.selectedRange() == NSRange(location: 5, length: 3))
        harness.editor.textView.moveSelectedLinesUp(nil)
        #expect(harness.text == "a\nbb\ncc\nd\n")
        #expect(harness.editor.textView.selectedRange() == NSRange(location: 3, length: 3))
    }

    /// A selection that stops at the start of a line does not take that line.
    @Test func leavesOutALineTheSelectionOnlyReaches() {
        let harness = EditorHarness("a\nb\nc\n")
        select(harness, 0, 2)
        harness.editor.textView.moveSelectedLinesDown(nil)
        #expect(harness.text == "b\na\nc\n")
        #expect(harness.editor.textView.selectedRange() == NSRange(location: 2, length: 2))
    }

    @Test func stopsAtTheFirstAndLastLines() {
        let harness = EditorHarness("a\nb")
        harness.place(0)
        harness.editor.textView.moveSelectedLinesUp(nil)
        harness.place(3)
        harness.editor.textView.moveSelectedLinesDown(nil)
        #expect(harness.text == "a\nb")
        #expect(harness.editor.textView.undoManager?.canUndo == false)
    }

    @Test func keepsTheNewlinesWhenTheLastLineHasNone() {
        let harness = EditorHarness("a\nb")
        harness.place(3)
        harness.editor.textView.moveSelectedLinesUp(nil)
        #expect(harness.text == "b\na")
        #expect(harness.caret == 1)
        harness.editor.textView.moveSelectedLinesDown(nil)
        #expect(harness.text == "a\nb")
        #expect(harness.caret == 3)
    }

    @Test func eachMoveIsUndoneOnItsOwn() {
        let harness = EditorHarness("a\nb\nc\n")
        harness.place(0)
        // Without key events, group each move as one key press would.
        let undoManager = harness.editor.textView.undoManager
        undoManager?.groupsByEvent = false
        for _ in 1...2 {
            undoManager?.beginUndoGrouping()
            harness.editor.textView.moveSelectedLinesDown(nil)
            undoManager?.endUndoGrouping()
        }
        #expect(harness.text == "b\nc\na\n")
        harness.editor.textView.undoManager?.undo()
        #expect(harness.text == "b\na\nc\n")
        harness.editor.textView.undoManager?.undo()
        #expect(harness.text == "a\nb\nc\n")
        #expect(harness.editor.lines == LineIndex(harness.text.utf16))
    }

    private static let folded = "x();\n{\n    b();\n}\ny();\n"
    private static let swapped = "x();\ny();\n{\n    b();\n}\n"

    private func fold(_ text: String, line: Int) async throws -> EditorHarness {
        let harness = EditorHarness(text)
        try await harness.wait(2) { harness.editor.fold(onLine: line) != nil }
        harness.editor.toggleFold(onLine: line)
        try #require(harness.editor.folding.collapsed.count == 1)
        return harness
    }

    /// The caret may be on either side of the placeholder.
    @Test(arguments: ["{", "}"])
    func aCollapsedFoldMovesWithItsLine(_ brace: String) async throws {
        let harness = try await fold(Self.folded, line: 1)
        harness.place((Self.folded as NSString).range(of: brace).location)
        harness.editor.textView.moveSelectedLinesDown(nil)
        #expect(harness.text == Self.swapped)
        #expect(harness.caret == (Self.swapped as NSString).range(of: brace).location)
        #expect(harness.editor.folding.collapsed.count == 1)
        #expect(harness.editor.visibleLines().map(\.line) == [0, 1, 2, 5])
    }

    @Test func aLineJumpsOverACollapsedFold() async throws {
        let harness = try await fold(Self.folded, line: 1)
        harness.place((Self.folded as NSString).range(of: "y").location)
        harness.editor.textView.moveSelectedLinesUp(nil)
        #expect(harness.text == Self.swapped)
        #expect(harness.caret == 5)
        #expect(harness.editor.folding.collapsed.count == 1)
        #expect(harness.editor.visibleLines().map(\.line) == [0, 1, 2, 5])
    }

    @Test func aSelectionAroundAFoldSurvivesTheMove() async throws {
        let harness = try await fold(Self.folded, line: 1)
        // From `x` through the closing brace.
        select(harness, 0, 17)
        harness.editor.textView.moveSelectedLinesDown(nil)
        #expect(harness.text == "y();\nx();\n{\n    b();\n}\n")
        #expect(harness.editor.textView.selectedRange() == NSRange(location: 5, length: 17))
        #expect(harness.editor.folding.collapsed.count == 1)
    }
}

@Suite(.quick(.seconds(2)))
@MainActor
struct MinimapTests {
    @Test func thePointerGoesThroughToTheText() throws {
        let harness = EditorHarness(String(repeating: "cube(1);\n", count: 80))
        harness.window.layoutIfNeeded()
        let minimap = harness.editor.minimap
        try #require(!minimap.isHidden)
        let middle = minimap.convert(
            NSPoint(x: minimap.bounds.midX, y: minimap.bounds.midY),
            to: nil
        )
        let content = try #require(harness.window.contentView)
        let hit = content.hitTest(content.superview?.convert(middle, from: nil) ?? middle)
        #expect(hit === harness.editor.textView)
    }
}

@Suite(.quick)
struct HoverTargetTests {
    private let source = "#translate([1, 0, 0]) cube(a * 2 % 3); // cube\n%sphere($fn = 8); *x();"

    private func subject(at text: String, after: Int = 0) -> HoverTarget.Subject? {
        let ns = source as NSString
        let found = ns.range(of: text)
        return HoverTarget.at(found.location + after, in: ns, tree: .parse(source))?.subject
    }

    @Test func tellsNamesModifiersAndOperatorsApart() {
        #expect(subject(at: "translate", after: 3) == .name("translate", isCall: true))
        #expect(subject(at: "#") == .modifier("#"))
        #expect(subject(at: "* 2") == .operation("*"))
        #expect(subject(at: "% 3") == .operation("%"))
        #expect(subject(at: "%sphere") == .modifier("%"))
        #expect(subject(at: "*x()") == .modifier("*"))
        #expect(subject(at: "$fn") == .name("$fn", isCall: false))
    }

    @Test func ignoresCommentsNumbersAndPunctuation() {
        #expect(subject(at: "// cube", after: 4) == nil)
        #expect(subject(at: "1, 0") == nil)
        #expect(subject(at: "([") == nil)
        #expect(subject(at: "= 8") == nil)
    }
}

@Suite(.quick(.seconds(3)))
@MainActor
struct HoverDocumentationTests {
    @Test func appearsAfterThePointerRestsAndFitsItsText() async throws {
        let harness = EditorHarness("difference() { cube(1); }\n")
        harness.editor.hoverDocumentationDelay = .milliseconds(50)
        try await harness.wait(0.3)
        let box = try #require(harness.editor.rect(forCharacterAt: 2))
        harness.editor.hover(at: NSPoint(x: box.midX, y: box.midY))
        #expect(!harness.editor.hoverPanel.isVisible)
        try await harness.wait(2) { harness.editor.hoverPanel.isVisible }
        #expect(harness.editor.hoverPanel.model.selected?.name == "difference")
        let frame = try #require(harness.editor.hoverPanel.frame)
        #expect(frame.height > 80)
        harness.editor.dismissPopups()
        #expect(!harness.editor.hoverPanel.isVisible)
    }
}
