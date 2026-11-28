import AppKit
import Testing

@testable import Scadifier

@Suite(.quick)
struct OutlineTests {
    private func outline(_ source: String) -> [OutlineItem] {
        SyntaxOutline.outline(of: SyntaxTree.parse(source), text: Array(source.utf16))
    }

    /// One line per item: indentation, kind, name and detail.
    private func describe(_ items: [OutlineItem], _ indent: String = "") -> [String] {
        items.flatMap { item in
            let line = "\(indent)\(item.kind.rawValue) \(item.name)"
            let detail = item.detail.isEmpty ? "" : " | \(item.detail)"
            return [line + item.modifiers + detail] + describe(item.children, indent + "  ")
        }
    }

    @Test func listsDeclarationsAndShapesInOrder() {
        let source = """
            include <MCAD/gears.scad>
            use <lib.scad>
            /* [Dimensions] */
            width = 60;
            function inner(size, wall = 2) = size - 2 * wall;
            module body(r) {
                local = 3;
                difference() {
                    cube(width);
                    translate([1, 1, 1]) sphere(r);
                }
            }
            // MARK: - Scene
            body(2);
            translate([0, 1, 0]) color("steelblue") body(1);
            echo("nothing to see");
            """
        #expect(
            describe(outline(source)) == [
                "file MCAD/gears.scad | include",
                "file lib.scad | use",
                "section Dimensions",
                "variable width | 60",
                "function inner | (size, wall = 2)",
                "module body | (r)",
                "  shape difference",
                "    shape cube",
                "    shape sphere | translate",
                "section Scene",
                "shape body",
                "shape body | translate › color",
            ]
        )
    }

    @Test func listsControlFlowAndModifiers() {
        let source = """
            #translate([1, 0, 0]) for (i = [0:3]) { cube(i); }
            if (true) cube(); else { sphere(); }
            *union() { %cube(); }
            """
        #expect(
            describe(outline(source)) == [
                "control for# | translate",
                "  shape cube",
                "control if | (true)",
                "  shape cube",
                "control else",
                "  shape sphere",
                "shape union*",
                "  shape cube%",
            ]
        )
    }

    @Test func identitiesAreUniqueAndSurviveEditsElsewhere() {
        func ids(_ items: [OutlineItem]) -> [String] { items.flatMap { [$0.id] + ids($0.children) } }
        let source = "module a() { cube(); cube(); }\ncube();\ncube();"
        let before = ids(outline(source))
        #expect(Set(before).count == before.count)
        #expect(ids(outline("\n\nx = 1;\n" + source)).filter { !$0.contains("variable") } == before)
    }

    @Test func findsTheInnermostItemAtTheCaret() {
        let source = "module a() {\n  union() { cube(); }\n}\nsphere();\n"
        let items = outline(source)
        func names(at text: String) -> [String] {
            items.path(to: (source as NSString).range(of: text).location).map(\.name)
        }
        #expect(names(at: "cube") == ["a", "union", "cube"])
        #expect(names(at: "union") == ["a", "union"])
        #expect(names(at: "sphere") == ["sphere"])
        #expect(items.path(to: (source as NSString).length).isEmpty)
        // Just after the semicolon still belongs to the statement.
        #expect(
            items.path(to: NSMaxRange((source as NSString).range(of: "sphere();"))).map(\.name) == ["sphere"]
        )
    }

    @Test func filteringKeepsAncestors() {
        let items = outline("module a() { union() { cube(); sphere(); } }\nx = 1;")
        #expect(describe(items.matching("SPH")) == ["module a", "  shape union", "    shape sphere"])
        #expect(items.matching("zzz").isEmpty)
    }

    @Test(arguments: [
        "", "{", "module", "module a(", "x = ", "translate([1,2,3])", "difference() { cube(",
        "}}}}", "module a() { cube(); \n b = 2;\n module c(", "/* [", "for(", "if (1) else",
    ])
    func copesWithHalfTypedText(_ source: String) {
        _ = outline(source)
    }

    @Test func keepsWhatStillMakesSenseAfterAnError() {
        let items = outline("module ok() { cube(); }\nx = ;\nfunction f() = 1;\n)))")
        #expect(items.contains { $0.name == "ok" })
        #expect(items.contains { $0.name == "f" })
    }

    @Test func survivesVeryDeepNesting() {
        _ = outline(String(repeating: "union() { ", count: 2_000) + String(repeating: "}", count: 2_000))
        _ = outline(String(repeating: "translate([1,0,0]) ", count: 2_000) + "cube();")
    }
}

@Suite(.quick(.seconds(3)))
@MainActor
struct OutlineModelTests {
    private let source = "module a() {\n  cube();\n}\na();\n"

    private func harness() async throws -> EditorHarness {
        let harness = EditorHarness(source)
        try await harness.wait(2) { harness.editor.outline.items != nil }
        return harness
    }

    @Test func followsTheCaretToTheDeepestRowOnShow() async throws {
        let harness = try await harness()
        let outline = harness.editor.outline
        harness.place((source as NSString).range(of: "cube").location)
        #expect(outline.rows.map(\.item.name) == ["a", "a"])
        #expect(outline.currentID == outline.rows[0].id)
        outline.toggle(outline.rows[0].item)
        #expect(outline.rows.map(\.item.name) == ["a", "cube", "a"])
        #expect(outline.currentID == outline.rows[1].id)
    }

    @Test func jumpingMovesTheCaretAndOpensFolds() async throws {
        let harness = try await harness()
        let outline = harness.editor.outline
        try await harness.wait(2) { harness.editor.fold(onLine: 0) != nil }
        harness.editor.toggleFold(onLine: 0)
        #expect(!harness.editor.folding.collapsed.isEmpty)
        outline.filter = "cube"
        let cube = try #require(outline.rows.last?.item)
        outline.jump(to: cube)
        #expect(harness.caret == (source as NSString).range(of: "cube").location)
        #expect(harness.editor.folding.collapsed.isEmpty)
    }

    @Test func updatesAsTheTextChangesAndOffersAnExampleWhenBlank() async throws {
        let harness = EditorHarness("")
        let outline = harness.editor.outline
        try await harness.wait(2) { outline.items != nil }
        #expect(outline.items == [])
        #expect(outline.isDocumentBlank)

        outline.onInsertExample()
        harness.settle()
        try await harness.wait(2) { outline.items?.isEmpty == false }
        #expect(outline.items?.map(\.name) == ["size", "rounded_cube", "rounded_cube"])
        #expect(!outline.isDocumentBlank)
        // The example is an ordinary edit.
        harness.editor.textView.undoManager?.undo()
        try await harness.wait(2) { outline.items?.isEmpty == true }
        #expect(harness.text.isEmpty)
    }
}
