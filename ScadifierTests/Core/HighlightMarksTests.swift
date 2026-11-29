import Foundation
import Testing

@testable import Scadifier

@Suite(.quick)
struct HighlightMarksTests {
    /// The text from where marking the zero-based `line` would put the `#`.
    private func marked(_ source: String, line: Int) -> String? {
        let lines = LineIndex(source.utf16)
        return HighlightMarks.statementStart(
            in: SyntaxTree.parse(source),
            line: lines.contentRange(ofLine: line)
        ).map { (source as NSString).substring(from: $0) }
    }

    @Test(arguments: [
        "cube(1);",
        "    translate([1, 0, 0]) cube(1);",
        "for (i = [0:2]) cube(i);",
        "intersection_for (i = [0:2]) cube(i);",
        "if (true) cube(1);",
        "let (a = 1) cube(a);",
        "assert(true) cube(1);",
        "*cube(1);",
    ])
    func marksTheOutermostStatement(_ source: String) {
        #expect(marked(source, line: 0) == source.trimmingCharacters(in: .whitespaces))
    }

    @Test(arguments: [
        "", "x = 5;", "// cube(1);", "/* cube(1); */", "module m() {", "function f(x) = abs(x);",
        "include <a.scad>", "{", "}",
    ])
    func offersNothingWhereAHashCannotGo(_ source: String) {
        #expect(marked(source, line: 0) == nil)
    }

    @Test func looksOnlyAtStatementsStartingOnTheLine() {
        let source = "difference() {\n    cube(\n        10);\n    sphere(1);\n}"
        #expect(marked(source, line: 0) == source)
        #expect(marked(source, line: 1)?.hasPrefix("cube(") == true)
        #expect(marked(source, line: 2) == nil)
        #expect(marked(source, line: 3)?.hasPrefix("sphere") == true)
        #expect(marked(source, line: 4) == nil)
    }

    @Test func insertsAHashAtEveryMarkThatStillStartsAStatement() {
        let source = "// 𝔘\ncube(1);\nx = 2;\ntranslate([0, 0, 1]) sphere(1);\n"
        let text = source as NSString
        let marks = Set(["cube", "x =", "sphere"].map { text.range(of: $0).location })
        #expect(
            HighlightMarks.apply(marks, to: source, tree: SyntaxTree.parse(source))
                == "// 𝔘\n#cube(1);\nx = 2;\ntranslate([0, 0, 1]) #sphere(1);\n"
        )
        #expect(HighlightMarks.apply([], to: source, tree: SyntaxTree.parse(source)) == source)
    }
}

/// What gets marked must be something the compiler accepts a `#` on.
@Suite(.quick(.seconds(5)))
struct HighlightMarksRenderTests {
    @Test(arguments: [
        "cube(1);",
        "for (i = [0:2]) translate([i * 3, 0, 0]) cube(1);",
        "intersection_for (i = [0:1]) translate([i / 2, 0, 0]) cube(1);",
        "if (true) cube(1);",
        "let (a = 1) cube(a);",
        "assert(true) cube(1);",
        "square(2);",
    ])
    func theCompilerHighlightsAMarkedStatement(_ source: String) async throws {
        let backend = OpenSCADBackend(
            executable: try #require(CompilerLocator.locate(preferred: nil, environment: [:]))
        )
        let marked = HighlightMarks.apply([0], to: source, tree: SyntaxTree.parse(source))
        #expect(marked == "#" + source)
        let model = try await backend.render(source: marked, directory: nil)
        #expect(!model.mesh.overlay.isEmpty)
    }
}
