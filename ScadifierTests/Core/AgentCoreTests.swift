import Foundation
import Testing
import simd

@testable import Scadifier

/// A box from `low` to `high` as the renderer has it: three vertices a triangle.
private func box(_ low: SIMD3<Float>, _ high: SIMD3<Float>) -> [Mesh.Vertex] {
    let c = (0..<8).map { i in
        SIMD3(i & 1 == 0 ? low.x : high.x, i & 2 == 0 ? low.y : high.y, i & 4 == 0 ? low.z : high.z)
    }
    // Counterclockwise from outside.
    let faces = [[0, 2, 3, 1], [4, 5, 7, 6], [0, 1, 5, 4], [2, 6, 7, 3], [0, 4, 6, 2], [1, 3, 7, 5]]
    return faces.flatMap { f in
        [f[0], f[1], f[2], f[0], f[2], f[3]].map { index in
            Mesh.Vertex(x: c[index].x, y: c[index].y, z: c[index].z, nx: 0, ny: 0, nz: 1, color: .max)
        }
    }
}

@Suite(.quick(.seconds(5)))
struct GeometryAnalyzerTests {
    private let cube = GeometryAnalyzer(Mesh(opaque: box(.zero, SIMD3(10, 20, 30)), translucent: []))

    @Test func measuresABox() {
        #expect(cube.size == SIMD3(10, 20, 30))
        #expect(abs(cube.volume - 6000) < 0.01)
        #expect(abs(cube.surfaceArea - 2200) < 0.01)
        #expect(cube.isManifold)
        #expect(cube.shellCount == 1)
    }

    @Test func castsRaysAndFindsWhatIsInside() {
        #expect(cube.hits(from: SIMD3(-5, 10, 15), direction: SIMD3(1, 0, 0)) == [5, 15])
        #expect(cube.contains(SIMD3(5, 5, 5)))
        #expect(!cube.contains(SIMD3(50, 5, 5)))
    }

    @Test func seesSeparateAndOpenShells() {
        let two = box(.zero, SIMD3(1, 1, 1)) + box(SIMD3(3, 0, 0), SIMD3(4, 1, 1))
        #expect(GeometryAnalyzer(Mesh(opaque: two, translucent: [])).shellCount == 2)
        let open = Array(box(.zero, SIMD3(1, 1, 1)).dropLast(3))
        #expect(!GeometryAnalyzer(Mesh(opaque: open, translucent: [])).isManifold)
    }

    @Test func runsChecks() {
        let pass = cube.run(["type": "bbox_size", "expected": [10, 20, 30]])
        #expect(pass["pass"] == true)
        let fail = cube.run(["type": "shell_count", "equals": 2])
        #expect(fail["pass"] == false)
        #expect(fail["measured"] == 1)
    }
}

@Suite(.quick(.seconds(5)))
struct ProjectTextTests {
    private let text = "a = 1;\ncube(a);\ncube(a);\n"

    @Test func appliesEditsAllOrNone() throws {
        let edited = try ProjectText.apply([.init(old: "a = 1;", new: "a = 2;")], to: text)
        #expect(edited.hasPrefix("a = 2;"))
        #expect(throws: ProjectText.Failure.self) {
            try ProjectText.apply(
                [.init(old: "a = 1;", new: "a = 2;"), .init(old: "nope", new: "")],
                to: text
            )
        }
    }

    @Test func refusesAnAmbiguousEditUnlessAllAreMeant() throws {
        #expect(throws: ProjectText.Failure.self) {
            try ProjectText.apply([.init(old: "cube(a);", new: "x();")], to: text)
        }
        let all = try ProjectText.apply([.init(old: "cube(a);", new: "x();", replacesAll: true)], to: text)
        #expect(all == "a = 1;\nx();\nx();\n")
    }

    @Test func keepsPathsToTheOneFile() {
        for path in ["../main.scad", "/etc/passwd", "other.scad"] {
            #expect(throws: ProjectText.Failure.self) { try ProjectText.check(path: path) }
        }
    }

    @Test(arguments: [
        ("", "cube(1);", true),
        ("a = 1;\nb = 2;\ncube(a);\n", "r = 5;\nsphere(r);\n", true),
        ("a = 1;\nb = 2;\ncube(a);\n", "a = 3;\nb = 2;\ncube(a);\n", false),
        ("cube(1);\n", "", false),
    ])
    func tellsARewriteFromAnEdit(_ old: String, _ new: String, _ isRewrite: Bool) {
        #expect(ProjectText.isRewrite(from: old, to: new) == isRewrite)
    }

    @Test func countsLinesAddedAndRemoved() {
        let changes = ProjectText.lineChanges(from: text, to: "a = 2;\ncube(a);\ncube(a);\nsphere(a);\n")
        #expect(changes.added == 2)
        #expect(changes.removed == 1)
    }

    @Test(arguments: [("abc", "abXc"), ("a😀b", "a😁b"), ("", "x"), ("xx", "x")])
    func findsTheOneStretchThatChanged(_ old: String, _ new: String) {
        let change = ProjectText.change(from: old, to: new)
        #expect((old as NSString).replacingCharacters(in: change.range, with: change.replacement) == new)
    }
}

@Suite(.quick(.seconds(5)))
struct FinishGateTests {
    private let plan = [PlanItem(id: "r1", kind: "requirement", text: "40 wide", status: "done")]
    private let verified = Verification(compiledRevision: 3, compileErrors: [], renderedRevision: 3)
    private let input: JSONValue = ["summary": "Done.", "requirements": [["id": "r1", "met": true]]]

    @Test func acceptsVerifiedWork() {
        #expect(FinishGate.problems(input, revision: 3, verification: verified, plan: plan).isEmpty)
    }

    @Test func refusesStaleVerification() {
        #expect(FinishGate.problems(input, revision: 4, verification: verified, plan: plan).count == 2)
    }

    @Test func refusesMissingAndUnexplainedRequirements() {
        let none: JSONValue = ["summary": "Done."]
        #expect(FinishGate.problems(none, revision: 3, verification: verified, plan: plan).count == 1)
        let unmet: JSONValue = ["requirements": [["id": "r1", "met": false]]]
        #expect(FinishGate.problems(unmet, revision: 3, verification: verified, plan: plan).count == 1)
    }
}

@Suite(.quick(.seconds(5)))
struct MessageStreamTests {
    private func feed(_ text: String) -> StreamAccumulator {
        var parser = SSEParser()
        var message = StreamAccumulator()
        for byte in text.utf8 {
            if let event = parser.push(byte) { message.receive(event) }
        }
        return message
    }

    @Test func assemblesThinkingTextAndToolInput() {
        let message = feed(
            """
            event: content_block_start
            data: {"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":"","signature":""}}

            data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"sig"}}

            data: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"t","name":"read_file","input":{}}}

            data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\\"path\\":"}}

            data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"\\"main.scad\\"}"}}

            data: {"type":"content_block_stop","index":1}

            data: {"type":"message_delta","delta":{"stop_reason":"tool_use"}}

            data: {"type":"message_stop"}

            event: scadifier_usage
            data: {"cost_micro_usd":12}


            """
        )
        #expect(message.content[0]["signature"] == "sig")
        #expect(message.content[1]["input"] == ["path": "main.scad"])
        #expect(message.stopReason == "tool_use")
        #expect(message.isComplete)
        #expect(message.usage?["cost_micro_usd"] == 12)
    }
}

@Suite(.quick(.seconds(5)))
struct ModelHistoryTests {
    private func call(_ id: String, _ name: String = "read_file") -> JSONValue {
        ["type": "tool_use", "id": .string(id), "name": .string(name), "input": [:]]
    }

    @Test func answersEveryCallInOrderAndDropsIncompleteMessages() throws {
        var cut = AgentMessage(role: .assistant, content: [ContentBlock.text("half")])
        cut.incomplete = true
        let messages = ModelHistory.messages(from: [
            AgentMessage(role: .user, content: [ContentBlock.text("go")]),
            AgentMessage(role: .assistant, content: [call("a"), call("b")]),
            AgentMessage(role: .user, content: [ContentBlock.toolResult("b", [])]),
            AgentMessage(role: .user, content: [ContentBlock.text("more")]),
            cut,
        ])
        #expect(messages.count == 3)
        let content = try #require(messages[2]["content"]?.arrayValue)
        #expect(content.map { $0["tool_use_id"]?.stringValue } == ["a", "b", nil])
        #expect(content[0]["is_error"] == true)
    }

    @Test func neverChangesWhatWasAlreadySent() {
        let thread = (1...4).flatMap { n in
            [
                AgentMessage(role: .assistant, content: [call("r\(n)", "render_views")]),
                AgentMessage(
                    role: .user,
                    content: [ContentBlock.toolResult("r\(n)", [ContentBlock.image("img_\(n)")])]
                ),
            ]
        }
        let earlier = ModelHistory.messages(from: Array(thread.prefix(4)))
        let later = ModelHistory.messages(from: thread)
        #expect(Array(later.prefix(earlier.count)) == earlier)
    }
}

@Suite(.quick(.seconds(5)))
struct AgentCompilerTextTests {
    @Test(arguments: [
        "include </etc/hosts>", "use <../x.scad>", "import(\"/tmp/a.stl\");", "surface(file = name);",
    ])
    func refusesFilesOutsideTheProject(_ source: String) {
        #expect(AgentCompiler.forbiddenReference(in: source) != nil)
    }

    @Test func allowsLibrariesAndIgnoresComments() {
        #expect(AgentCompiler.forbiddenReference(in: "use <MCAD/gears.scad>\n// include </etc/x>") == nil)
    }

    @Test func quotesParameters() throws {
        let defines = try AgentCompiler.defines(["a": "x\"y", "b": [1, true]])
        #expect(defines == ["-D", "a=\"x\\\"y\"", "-D", "b=[1,true]"])
        #expect(throws: ProjectText.Failure.self) { try AgentCompiler.defines(["a;b": 1]) }
    }

    @Test func reportsMadeUpNamesAsErrors() {
        let issue = CompileIssue.classify(
            CompilerDiagnostic(line: 2, severity: .warning, message: "Ignoring unknown module 'cubee'")
        )
        #expect(issue.severity == .error)
        #expect(issue.kind == "unknown_module")
    }
}
