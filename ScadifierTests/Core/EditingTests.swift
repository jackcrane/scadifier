import Foundation
import Testing

@testable import Scadifier

@Suite(.quick)
struct IndenterTests {
    /// `|` marks the caret; returns the text after pressing Return there.
    private func pressReturn(_ marked: String) -> String {
        let caret = (marked as NSString).range(of: "|").location
        let source = marked.replacingOccurrences(of: "|", with: "")
        let newline = Indenter(text: source as NSString, tree: .parse(source), unit: "    ").newline(
            at: caret
        )
        let result = NSMutableString(string: source)
        result.insert(newline.insertion, at: caret)
        result.insert("|", at: caret + newline.caret)
        return result as String
    }

    @Test(arguments: [
        ("module m() {|", "module m() {\n    |"),
        ("module m() {|}", "module m() {\n    |\n}"),
        ("    x = [|]", "    x = [\n        |\n    ]"),
        ("translate([1,0,0])|", "translate([1,0,0])\n    |"),
        ("translate([1,0,0])\n    cube();|", "translate([1,0,0])\n    cube();\n|"),
        (
            "{\n    a()\n        b()\n            c();|\n}",
            "{\n    a()\n        b()\n            c();\n    |\n}"
        ),
        ("if (x)\n    a();\nelse|", "if (x)\n    a();\nelse\n    |"),
        ("function f(x) =|", "function f(x) =\n    |"),
        ("    cube(1);|", "    cube(1);\n    |"),
        ("    cube(1); // done {|", "    cube(1); // done {\n    |"),
        ("    s = \"{\";|", "    s = \"{\";\n    |"),
        ("hull() {\n    a();\n}|", "hull() {\n    a();\n}\n|"),
        ("difference()\n{\n    a();\n}|", "difference()\n{\n    a();\n}\n|"),
        (
            "    for (i = [0:3])\n        translate([i,0,0]) {\n            a();\n        }|",
            "    for (i = [0:3])\n        translate([i,0,0]) {\n            a();\n        }\n    |"
        ),
        ("x = foo(a,\n        b);|", "x = foo(a,\n        b);\n|"),
        ("v = [\n    1,|", "v = [\n    1,\n    |"),
        ("  /* note|", "  /* note\n  |"),
        ("|", "\n|"),
    ])
    func indentsFromContext(_ input: String, _ expected: String) {
        #expect(pressReturn(input) == expected)
    }

    @Test func indentsByTwoColumnsUnlessToldOtherwise() {
        let source = "module m() {"
        let indenter = Indenter(text: source as NSString, tree: .parse(source))
        #expect(indenter.newline(at: source.utf16.count).insertion == "\n  ")
        #expect(TabSize.unit(0) == " ")
        #expect(TabSize.unit(40).count == 8)
    }

    @Test func alignsClosersWithTheirOpener() {
        let source = "module m() {\n    if (a) {\n        b();\n        "
        let indenter = Indenter(text: source as NSString, tree: .parse(source), unit: "    ")
        #expect(indenter.indentForCloser("}", at: source.utf16.count) == "    ")
    }
}

@Suite(.quick)
struct AutoPairTests {
    private func action(_ typed: String, _ marked: String, closers: Set<Int> = [], inside: Bool = false)
        -> AutoPair.Action
    {
        let caret = (marked as NSString).range(of: "|").location
        return AutoPair.action(
            typing: typed,
            selection: NSRange(location: caret, length: 0),
            text: marked.replacingOccurrences(of: "|", with: "") as NSString,
            autoClosers: closers,
            inCommentOrString: inside
        )
    }

    @Test func pairsWhereItHelps() {
        #expect(action("(", "cube|") == .insertPair("()"))
        #expect(action("[", "cube(|)") == .insertPair("[]"))
        #expect(action("\"", "x = |;") == .insertPair("\"\""))
        #expect(action("(", "|cube") == .insert)
        #expect(action("(", "// |", inside: true) == .insert)
        #expect(action("\"", "it|") == .insert)
        #expect(action("\"", "x = \"abc |") == .insert)
    }

    @Test func overtypesOnlyItsOwnClosers() {
        #expect(action(")", "f(|)", closers: [2]) == .overtype)
        #expect(action(")", "f(|)") == .insert)
        #expect(action("\"", "\"a|\"", closers: [2], inside: true) == .overtype)
    }
}
