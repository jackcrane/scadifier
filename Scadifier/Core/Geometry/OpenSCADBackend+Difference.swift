import Foundation

nonisolated extension OpenSCADBackend {
    /// A program to build and the folder its paths start from.
    typealias Program = (source: String, directory: URL)

    private static let sameColor = OFFParser.color(180, 186, 196, 255)
    private static let differentColor = OFFParser.color(229, 72, 77, 255)

    struct Difference: Sendable {
        /// Both models as one: gray where both are solid, red where only one is.
        var mesh: Mesh
        var isSame: Bool
    }

    /// Where two programs' solids differ. `nil` for a side stands for nothing.
    /// Throws for what has no solid to compare, such as a 2D drawing.
    @concurrent
    func difference(before: Program?, after: Program?) async throws -> Difference {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "difference-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let old = try await solid(before, to: folder.appending(path: "before.stl"))
        let new = try await solid(after, to: folder.appending(path: "after.stl"))
        func load(_ url: URL) -> String { "import(\"\(url.lastPathComponent)\");" }

        var same: [Mesh.Vertex] = []
        var different: [Mesh.Vertex] = []
        switch (old, new) {
        case (let old?, let new?):
            same = try await build("intersection() { \(load(old)) \(load(new)) }", in: folder)
            different = try await build("difference() { \(load(old)) \(load(new)) }", in: folder)
            different += try await build("difference() { \(load(new)) \(load(old)) }", in: folder)
        case (let only?, nil), (nil, let only?):
            different = try await build(load(only), in: folder)
        case (nil, nil):
            break
        }
        let vertices =
            Self.painted(same, Self.sameColor) + Self.painted(different, Self.differentColor)
        return Difference(mesh: Mesh(opaque: vertices, translucent: []), isSame: different.isEmpty)
    }

    private static func painted(_ vertices: [Mesh.Vertex], _ color: UInt32) -> [Mesh.Vertex] {
        vertices.map { vertex in
            var vertex = vertex
            vertex.color = color
            return vertex
        }
    }

    /// Writes a program's solid to `output`; `nil` if it builds nothing.
    @concurrent
    private func solid(_ program: Program?, to output: URL) async throws -> URL? {
        guard let program else { return nil }
        let outcome = try await OpenSCADProcess(executable: executable, timeout: renderTimeout).run(
            ["--export-format", "binstl", "-o", output.path, "-"],
            source: program.source,
            directory: program.directory
        )
        if outcome.timedOut { throw Self.timeoutFailure }
        if outcome.log.contains("Current top level object is empty") { return nil }
        if outcome.log.contains("Current top level object is not a 3D object") {
            throw CompilerFailure(errorDescription: "2D drawings can't be compared as solids.")
        }
        guard outcome.status == 0, FileManager.default.fileExists(atPath: output.path) else {
            throw Self.failure(from: outcome)
        }
        return output
    }

    /// The triangles of a program working on files already in `folder`.
    @concurrent
    private func build(_ source: String, in folder: URL) async throws -> [Mesh.Vertex] {
        let output = folder.appending(path: "part.off")
        try? FileManager.default.removeItem(at: output)
        let outcome = try await OpenSCADProcess(executable: executable, timeout: renderTimeout).run(
            ["-o", output.path, "-"],
            source: source,
            directory: folder
        )
        if outcome.timedOut { throw Self.timeoutFailure }
        if let data = try? Data(contentsOf: output) { return try OFFParser.parse(data).vertices }
        if outcome.log.contains("Current top level object is empty") { return [] }
        throw Self.failure(from: outcome)
    }
}
