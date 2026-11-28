import Foundation

/// A compiler that can check a program. The editor knows nothing else about it, so
/// a different build of OpenSCAD only needs a new conformance (or just a new path).
nonisolated protocol CompilerBackend: Sendable {
    /// Short name shown in the editor's status bar.
    var name: String { get }

    /// Checks `source`. Throws `CancellationError` if the surrounding task is cancelled.
    /// - Parameter directory: where relative `include` and `use` paths resolve.
    @concurrent
    func check(source: String, directory: URL?) async throws -> [CompilerDiagnostic]
}

nonisolated struct CompilerFailure: Error, LocalizedError {
    var errorDescription: String?
}
