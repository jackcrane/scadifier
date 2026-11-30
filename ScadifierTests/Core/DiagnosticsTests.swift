import Foundation
import Testing

@testable import Scadifier

@Suite(.quick)
struct DiagnosticsTests {
    // Captured from OpenSCAD 2026.11.27.
    private let output = """
        WARNING: "x" was assigned on line 4 but was overwritten in file <stdin>, line 5
        WARNING: Ignoring unknown variable "b" in file <stdin>, line 1
        WARNING: Ignoring unknown module 'cubee' in file <stdin>, line 2
        ECHO: "hi"
        ERROR: Assertion 'false' failed: "boom" in file <stdin>, line 7
        TRACE: called by 'assert' in file <stdin>, line 7
        WARNING: Can't find include file 'nope.scad'. in file <stdin>, line 5
        ERROR: Parser error: syntax error in file <stdin>, line 2
        Can't parse file '<stdin>'!
        WARNING: something odd in file parts/lid.scad, line 9
        WARNING: no location here
        """

    @Test func parsesCompilerOutput() {
        let found = OpenSCADOutputParser.parse(output)
        #expect(found.map(\.line) == [5, 1, 2, 7, 5, 2, 9, nil])
        #expect(found[2].message == "Ignoring unknown module 'cubee'")
        #expect(found[3].severity == .error)
        #expect(found[6].otherFile == "parts/lid.scad")
    }

    @Test func anchorsReportsToTheNamedSymbolOrTheLine() {
        let source = "a = bb + b;\n    cubee(2);\n\n" as NSString
        let lines = LineIndex((source as String).utf16)
        let placed = DiagnosticPlacement.place(
            [
                CompilerDiagnostic(line: 1, severity: .warning, message: "Ignoring unknown variable \"b\""),
                CompilerDiagnostic(line: 2, severity: .warning, message: "Something else"),
                CompilerDiagnostic(line: 3, severity: .error, message: "On an empty line"),
                CompilerDiagnostic(line: 99, severity: .error, message: "Out of range"),
            ],
            in: source,
            lines: lines
        )
        #expect(placed.count == 3)
        #expect(placed[0].range == NSRange(location: 9, length: 1))
        #expect(placed[1].range == NSRange(location: 16, length: 9))
        #expect(placed[2].range.length == 1)
    }

    @Test func shiftsRangesWithEdits() {
        let edit = TextEdit(range: NSRange(location: 5, length: 0), newLength: 3)
        #expect(edit.shift(NSRange(location: 8, length: 2)) == NSRange(location: 11, length: 2))
        #expect(edit.shift(NSRange(location: 1, length: 2)) == NSRange(location: 1, length: 2))
        #expect(edit.shift(NSRange(location: 4, length: 3)) == nil)
    }
}

/// Runs the real compiler bundled with the app.
@Suite(.quick(.seconds(5)))
struct OpenSCADBackendTests {
    private var backend: OpenSCADBackend {
        OpenSCADBackend(executable: CompilerLocator.locate(preferred: nil, environment: [:])!)
    }

    @Test func isBundledWithTheApp() {
        #expect(backend.executable.path.hasPrefix(Bundle.main.bundlePath + "/Contents/SharedSupport/"))
    }

    @Test func unusablePathsFallBackToTheBundledCompiler() {
        let found = CompilerLocator.locate(preferred: "/nowhere/OpenSCAD.app", environment: [:])
        #expect(found == backend.executable)
    }

    @Test func reportsRealDiagnostics() async throws {
        let found = try await backend.check(source: "cube(1);\ncubee(2);\n", directory: nil).diagnostics
        #expect(found.count == 1)
        #expect(found.first?.line == 2)
        #expect(found.first?.otherFile == nil)
    }

    @Test func reportsParserErrorsAndCleanFiles() async throws {
        let broken = try await backend.check(source: "cube([1,2,3)\n", directory: nil)
        #expect(broken.diagnostics.first?.severity == .error)
        #expect(try await backend.check(source: "cube(1);\n", directory: nil) == CompilerReport())
    }

    @Test func returnsEchoes() async throws {
        let report = try await backend.check(source: "echo(\"hi\");\necho(1 + 1);\n", directory: nil)
        #expect(report.echoes.map(\.line) == [1, 2])
        #expect(report.echoes.map(\.plainText) == ["hi", "2"])
    }

    @Test func echoesAreNamedAfterTheirArguments() async throws {
        let source = "w = 10; // echo(0)\necho(\"Width:\", w, size = [w, 2],\n  \"a, b\");\necho();\n"
        let echoes = try await backend.check(source: source, directory: nil).echoes
        #expect(echoes.map(\.line) == [2, 4])
        #expect(echoes.first?.values.map(\.label) == ["Width", "size", nil])
        #expect(echoes.first?.values.map(\.text) == ["10", "[10, 2]", "a, b"])
        #expect(echoes.last?.values.isEmpty == true)
    }

    @Test func stringsPairOffAsNameAndValue() async throws {
        let source = "echo(\"hi\", \"HI\", \"odd\");\necho(\"kept\", a = 1);\n"
        let echoes = try await backend.check(source: source, directory: nil).echoes
        #expect(echoes.map(\.plainText) == ["hi: HI, odd", "kept, a: 1"])
    }

    @Test func findsTheEchoAtAnOffset() {
        let source = "cube(1);\necho(1, echo(2) 3);"
        let at = { (offset: Int) in EchoInstrumentation.call(at: offset, in: source) }
        #expect(at(0) == nil)
        #expect(at(9) == 0)
        #expect(at(18) == 1)
        #expect(at(source.count - 1) == nil)
    }

    @Test func handlesLargeInputAndOutput() async throws {
        let source = String(repeating: "cubee();\n", count: 20_000)
        let found = try await backend.check(source: source, directory: nil)
        #expect(!found.diagnostics.isEmpty)
    }

    @Test func cancellationStopsARunningCheck() async throws {
        let slow = "function f(n) = n == 0 ? 0 : f(n - 1) + f(n - 1);\necho(f(40));\n"
        let started = ContinuousClock.now
        let backend = backend
        let task = Task { try await backend.check(source: slow, directory: nil) }
        try await Task.sleep(for: .milliseconds(300))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(ContinuousClock.now - started < .seconds(5))
    }
}
