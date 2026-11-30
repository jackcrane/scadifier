import Foundation

/// Runs an `openscad` executable over the text on standard input. Exporting CSG
/// evaluates the program without computing geometry, which keeps checks quick.
nonisolated struct OpenSCADBackend: CompilerBackend {
    var executable: URL
    var timeout: Duration = .seconds(30)
    /// Full geometry takes far longer than a check.
    var renderTimeout: Duration = .seconds(300)

    var name: String { "OpenSCAD" }

    @concurrent
    func check(source: String, directory: URL?) async throws -> CompilerReport {
        let (instrumented, calls) = EchoInstrumentation.instrument(source)
        let outcome = try await OpenSCADProcess(executable: executable, timeout: timeout).run(
            ["-o", "/dev/null", "--export-format", "csg", "-"],
            source: instrumented,
            directory: directory
        )
        let found = OpenSCADOutputParser.parse(outcome.log)
        if outcome.timedOut {
            throw CompilerFailure(errorDescription: "The compiler timed out.")
        }
        // A failure with nothing to show for it means the compiler itself is broken.
        if found.isEmpty, outcome.status != 0 {
            let reason = outcome.log.split(whereSeparator: \.isNewline).first.map(String.init)
            throw CompilerFailure(
                errorDescription: reason ?? "The compiler exited with status \(outcome.status)."
            )
        }
        return CompilerReport(
            diagnostics: found,
            echoes: OpenSCADOutputParser.echoes(in: outcome.log).map { LogEntry($0, calls: calls) }
        )
    }
}
