import Foundation
import Testing

@testable import Scadifier

@Suite(.quick)
struct SyntaxTests {
    private func spans(_ source: String) throws -> [(String, TokenKind)] {
        let query = try #require(HighlightQuery.shared)
        let units = Array(source.utf16)
        let found = query.spans(
            in: .parse(source),
            text: units,
            range: NSRange(location: 0, length: units.count)
        )
        // The last span painted over a range wins.
        var result: [NSRange: TokenKind] = [:]
        for span in found { result[span.range] = span.kind }
        return result.map { ((source as NSString).substring(with: $0.key), $0.value) }
    }

    @Test func highlightsFollowTheGrammarAndTheAdditions() throws {
        let found = try spans(
            "module m(a=1) { translate([a,0,0]) cube(sin(a) << 1); foo($fn); } // hi\nuse <x.scad>\ny = \"s\\n\";"
        )
        func kind(_ text: String) -> TokenKind? { found.first { $0.0 == text }?.1 }
        #expect(kind("module") == .keyword)
        #expect(kind("m") == .declaration)
        #expect(kind("translate") == .builtinModule)
        #expect(kind("cube") == .builtinModule)
        #expect(kind("sin") == .builtinFunction)
        #expect(kind("foo") == .moduleName)
        #expect(kind("$fn") == .specialVariable)
        #expect(kind("<<") == .operatorSymbol)
        #expect(kind("// hi") == .comment)
        #expect(kind("use") == .keyword)
        #expect(kind("\\n") == .escape)
        #expect(kind("1") == .number || kind("1") == .constant)
    }

    @Test(arguments: [
        "x = 1 | 2 & ~3 << 1 >> 0;",
        "x = 0x1F + 1e5 + 2E-3;",
        "font = 8bit_polyfont();",
        "#translate([1,0,0]) *cube(); %sphere(); !circle();",
        "a = [for (i=0, j=0; i<3; i=i+1) each [i, j]];",
        "f = function(x, y = 2) let(z = x) assert(z > 0) echo(z) z + y;",
    ])
    func parsesCompilerSyntax(_ source: String) {
        #expect(!SyntaxTree.parse(source).root.hasError)
    }

    @Test func reportsMissingAndStrayTokens() {
        // `cube(1) sphere(2);` would be valid: sphere is cube's child.
        let missing = "x = 1\ny = 2;"
        #expect(!SyntaxAnalysis.issues(in: .parse(missing), lines: LineIndex(missing.utf16)).isEmpty)

        let unclosed = "cube([1,2,3);\n\n\n"
        let issues = SyntaxAnalysis.issues(in: .parse(unclosed), lines: LineIndex(unclosed.utf16))
        #expect(!issues.isEmpty)
        // Never marks beyond the line where the problem starts.
        #expect(issues.allSatisfy { NSMaxRange($0.range) <= 13 })

        for source in ["", "x", "{", "}", "(", "\"", "/*", "module", "a = ", "𝕏 = 1;"] {
            let lines = LineIndex(source.utf16)
            for issue in SyntaxAnalysis.issues(in: .parse(source), lines: lines) {
                #expect(NSMaxRange(issue.range) <= source.utf16.count, "\(source)")
            }
        }
    }

    @Test func foldsModulesBlocksAndComments() {
        let source = """
            // one
            // two
            /* three
               four */
            module m() {
                x = [
                    1,
                ];
            }
            function f(a) =
                a + 1;
            """
        let lines = LineIndex(source.utf16)
        let folds = SyntaxAnalysis.folds(in: .parse(source), text: Array(source.utf16), lines: lines)
        #expect(folds.map(\.line) == [0, 2, 4, 5, 9])
        let block = folds[2]
        let hidden = (source as NSString).substring(with: block.hidden)
        #expect(hidden.hasPrefix("\n    x = ["))
        #expect(hidden.hasSuffix("];\n"))
    }

    @Test func matchesBracketsButNotInsideStringsOrComments() {
        let source = "f(a[0], \")\") ; // (\n"
        let tree = SyntaxTree.parse(source)
        #expect(SyntaxAnalysis.partner(ofBracketAt: 1, in: tree) == 11)
        #expect(SyntaxAnalysis.partner(ofBracketAt: 11, in: tree) == 1)
        #expect(SyntaxAnalysis.partner(ofBracketAt: 3, in: tree) == 5)
        #expect(SyntaxAnalysis.partner(ofBracketAt: 9, in: tree) == nil)
        #expect(SyntaxAnalysis.partner(ofBracketAt: 18, in: tree) == nil)
        #expect(SyntaxAnalysis.bracketPair(at: 12, in: tree, length: source.utf16.count)! == (11, 1))
    }

    @Test func knowsWhenTheCaretIsInACommentOrString() {
        let source = "a = \"hi\"; // note\n/* x */ b = 1;"
        let tree = SyntaxTree.parse(source)
        func inside(_ offset: Int) -> Bool { SyntaxAnalysis.isInCommentOrString(at: offset, in: tree) }
        #expect(!inside(4))
        #expect(inside(5))
        #expect(!inside(8))
        #expect(inside(17))
        #expect(inside(21))
        #expect(!inside(25))
    }

    @Test(.quick(.seconds(5))) @MainActor func incrementalServiceMatchesAFullParse() async throws {
        final class Received {
            var latest: [SyntaxIssue] = []
            var version = 0
        }
        let received = Received()
        let service = SyntaxService { result in
            if case .structure(let found, _, let issues, _, _) = result, found == received.version {
                received.latest = issues
            }
        }
        var text = "module a() { cube(1); }\n"
        service.reset(text, version: 0)
        var generator = SeededGenerator(seed: 3)
        let pieces = ["", "(", ")", "{", "}", ";", "\n", "cube", " ", "\"", "//", "é"]
        for step in 1...600 {
            let count = text.utf16.count
            let location = Int.random(in: 0...count, using: &generator)
            let range = NSRange(
                location: location,
                length: Int.random(in: 0...min(3, count - location), using: &generator)
            )
            let piece = pieces.randomElement(using: &generator)!
            text = (text as NSString).replacingCharacters(in: range, with: piece)
            received.version = step
            service.apply(
                TextEdit(range: range, newLength: piece.utf16.count),
                replacement: Array(piece.utf16),
                version: step
            )
            if step % 100 == 0 {
                service.waitUntilIdle()
                try await Task.sleep(for: .milliseconds(20))
                let expected = SyntaxAnalysis.issues(in: .parse(text), lines: LineIndex(text.utf16))
                #expect(received.latest == expected, "step \(step)")
            }
        }
    }
}
