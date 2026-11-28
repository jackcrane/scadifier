import Foundation

nonisolated struct RenderedModel: Sendable, Equatable {
    var mesh = Mesh()
    /// Errors, warnings and `echo` output from the render.
    var messages: [String] = []
    /// The program has only 2D shapes, shown here as a thin slab.
    var isFlat = false
}

/// A compiler that can turn a program into geometry.
nonisolated protocol ModelBackend: Sendable {
    /// Throws `CancellationError` if cancelled, `CompilerFailure` if nothing could be built.
    /// A program that builds nothing returns an empty mesh.
    @concurrent
    func render(source: String, directory: URL?) async throws -> RenderedModel
}
