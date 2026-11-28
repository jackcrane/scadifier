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
