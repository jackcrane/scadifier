import Foundation

nonisolated extension OpenSCADBackend {
    /// Builds the program's solid and writes it as a binary STL file. Throws
    /// `CompilerFailure` if there is nothing solid to write.
    @concurrent
    func exportSTL(source: String, directory: URL?, to output: URL) async throws {
        let outcome = try await OpenSCADProcess(executable: executable, timeout: renderTimeout).run(
            ["--export-format", "binstl", "-o", output.path, "-"],
            source: source,
            directory: directory
        )
        if outcome.timedOut { throw Self.timeoutFailure }
        if outcome.log.contains("Current top level object is not a 3D object") {
            throw CompilerFailure(errorDescription: "The model is a 2D drawing, which cannot be 3D printed.")
        }
        if outcome.log.contains("Current top level object is empty") {
            throw CompilerFailure(errorDescription: "There is nothing to print.")
        }
        guard outcome.status == 0, FileManager.default.fileExists(atPath: output.path) else {
            throw Self.failure(from: outcome)
        }
    }
}
