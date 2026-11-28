import Foundation
import Testing

@testable import Scadifier

@Suite(.quick)
struct CompletionTests {
    private func prefix(_ marked: String) -> String? {
        let caret = (marked as NSString).range(of: "|").location
        let source = marked.replacingOccurrences(of: "|", with: "") as NSString
        return CompletionEngine.prefixRange(in: source, caret: caret).map { source.substring(with: $0) }
    }

    @Test func findsTheFragmentBeforeTheCaret() {
        #expect(prefix("cu|") == "cu")
        #expect(prefix("x = $f|") == "$f")
        #expect(prefix("$|") == "$")
        #expect(prefix("a(12|") == nil)
        #expect(prefix("v.x|") == nil)
        #expect(prefix("module cu|") == nil)
        #expect(prefix("function  si|") == nil)
        #expect(prefix("cube(|") == nil)
    }

    @Test(
        arguments: [
            ("cylinder(|)", "cylinder"),
            ("cylinder(h = 10, r = |", "cylinder"),
            ("translate([cos(a), |", "translate"),
            ("translate([cos(|", "cos"),
            ("a = (1 + |", nil),
            ("cube(\")\", |", "cube"),
            ("cube(1) |", nil),
            ("hull() {\n    |", nil),
            ("module m(|", nil),
            ("// cube(|", nil),
        ] as [(String, String?)]
    )
    func findsTheEnclosingCall(_ marked: String, _ expected: String?) {
        let caret = (marked as NSString).range(of: "|").location
        let source = marked.replacingOccurrences(of: "|", with: "") as NSString
        #expect(CompletionEngine.enclosingCall(in: source, caret: caret)?.name == expected)
    }

    @Test func ranksPrefixMatches() async {
        let engine = CompletionEngine()
        func names(_ prefix: String) async -> [String] {
            await engine.completions(for: CompletionContext(prefix: prefix, text: "", caret: 0)).map(\.name)
        }
        #expect(await names("cu") == ["cube"])
        #expect(await names("$f").sorted() == ["$fa", "$fn", "$fs"])
        #expect(await names("rot") == ["rotate", "rotate_extrude"])
        #expect(await names("extr") == ["linear_extrude", "rotate_extrude"])
        #expect(await names("zzz").isEmpty)
    }

    private struct ExtraSource: SymbolSource {
        func symbols(in context: CompletionContext) async -> [Symbol] {
            [
                Symbol(
                    name: "cuboid",
                    kind: .module,
                    signature: "cuboid()",
                    summary: "",
                    details: "",
                    documentationURL: nil,
                    isCallable: true,
                    takesArguments: true
                )
            ]
        }
    }

    @Test func mergesAdditionalSources() async {
        let engine = CompletionEngine(sources: [BuiltinSymbolSource(), ExtraSource()])
        let found = await engine.completions(for: CompletionContext(prefix: "cub", text: "", caret: 3))
        #expect(found.map(\.name) == ["cube", "cuboid"])
    }

    @Test func everyBuiltinIsDocumented() {
        for symbol in BuiltinSymbols.all {
            #expect(!symbol.signature.isEmpty && !symbol.summary.isEmpty && !symbol.details.isEmpty)
            #expect(symbol.documentationURL != nil, "\(symbol.name)")
        }
        #expect(Set(BuiltinSymbols.all.map(\.id)).count == BuiltinSymbols.all.count)
    }
}
