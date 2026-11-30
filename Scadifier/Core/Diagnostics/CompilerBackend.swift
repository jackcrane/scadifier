import Foundation

/// A compiler that can check a program. The editor knows nothing else about it, so
/// a different build of OpenSCAD only needs a new conformance (or just a new path).
nonisolated protocol CompilerBackend: Sendable {
    /// Short name shown in the editor's status bar.
    var name: String { get }

    /// Checks `source`, evaluating it, so that what it echoes comes back too. Throws `CancellationError` if the surrounding task is cancelled.
    /// - Parameter directory: where relative `include` and `use` paths resolve.
    @concurrent
    func check(source: String, directory: URL?) async throws -> CompilerReport
}

/// What a check found.
nonisolated struct CompilerReport: Sendable, Equatable {
    var diagnostics: [CompilerDiagnostic] = []
    /// What each `echo()` printed, in order.
    var echoes: [LogEntry] = []
}

nonisolated struct CompilerFailure: Error, LocalizedError {
    var errorDescription: String?
}
