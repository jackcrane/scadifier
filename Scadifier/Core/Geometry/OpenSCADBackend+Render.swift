import Foundation

nonisolated extension OpenSCADBackend: ModelBackend {
    /// Thickness given to 2D shapes so they can be shown with the 3D ones' machinery.
    static let flatThickness = 0.01

    @concurrent
    func render(source: String, directory: URL?) async throws -> RenderedModel {
        var model = try await renderGeometry(source: source, directory: directory)
        // Without a `#` or `%` in the text there is nothing to look for.
        if source.contains("#") || source.contains("%") {
            model.mesh.addOverlay(
                try await overlay(source: source, directory: directory, isFlat: model.isFlat)
            )
        }
        return model
    }

    /// The triangles of whatever `%` and `#` mark, in drawing order. These are aids:
    /// one that cannot be built is left out and the model is shown without it.
    @concurrent
    private func overlay(source: String, directory: URL?, isFlat: Bool) async throws -> [Mesh.Vertex] {
        let folder = try Self.makeScratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let process = OpenSCADProcess(executable: executable, timeout: renderTimeout)

        let tree = folder.appending(path: "model.csg")
        _ = try await process.run(["-o", tree.path, "-"], source: source, directory: directory)
        guard let csg = try? String(contentsOf: tree, encoding: .utf8) else { return [] }

        let output = folder.appending(path: "overlay.off")
        func render(_ program: String) async throws -> OpenSCADProcess.Outcome {
            try? FileManager.default.removeItem(at: output)
            return try await process.run(["-o", output.path, "-"], source: program, directory: directory)
        }

        var result: [Mesh.Vertex] = []
        let layers: [(ModifierProgram.Modifier, UInt32)] = [
            (.background, OFFParser.backgroundColor), (.highlight, OFFParser.highlightColor),
        ]
        for (modifier, color) in layers {
            guard let marked = ModifierProgram.program(fromCSG: csg, marking: modifier) else { continue }
            // Flat shapes become slabs, a little proud of the model's own.
            let slab = "linear_extrude(height = \(Self.flatThickness * 2)) {\n\(marked)}\n"
            let outcome = try await render(isFlat ? slab : marked)
            if !isFlat, outcome.log.contains("not a 3D object") {
                _ = try await render(slab)
            }
            guard let data = try? Data(contentsOf: output), let mesh = try? OFFParser.parse(data) else {
                continue
            }
            result += mesh.vertices.map { vertex in
                var vertex = vertex
                vertex.color = color
                return vertex
            }
        }
        return result
    }

    private static func makeScratchFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "render-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @concurrent
    private func renderGeometry(source: String, directory: URL?) async throws -> RenderedModel {
        // Mesh output goes to a file: on standard output it interleaves with statistics.
        let folder = try Self.makeScratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let process = OpenSCADProcess(executable: executable, timeout: renderTimeout)

        let output = folder.appending(path: "model.off")
        let outcome = try await process.run(
            ["-o", output.path, "-"],
            source: source,
            directory: directory
        )
        var messages = Self.messages(in: outcome.log)
        if outcome.timedOut { throw Self.timeoutFailure }
        if let data = try? Data(contentsOf: output) {
            return RenderedModel(mesh: try OFFParser.parse(data), messages: messages)
        }
        if outcome.log.contains("Current top level object is empty") {
            return RenderedModel(messages: messages)
        }
        guard outcome.log.contains("Current top level object is not a 3D object") else {
            throw Self.failure(from: outcome)
        }

        // 2D only. CSG output is itself a program, without includes or variables, so
        // it can be wrapped in an extrusion and rendered.
        let tree = folder.appending(path: "model.csg")
        let evaluated = try await process.run(
            ["-o", tree.path, "-"],
            source: source,
            directory: directory
        )
        if evaluated.timedOut { throw Self.timeoutFailure }
        guard let csg = try? String(contentsOf: tree, encoding: .utf8) else {
            throw Self.failure(from: evaluated)
        }
        let slab = "linear_extrude(height = \(Self.flatThickness)) {\n\(csg)\n}\n"
        let flat = try await process.run(
            ["-o", output.path, "-"],
            source: slab,
            directory: directory
        )
        if flat.timedOut { throw Self.timeoutFailure }
        guard let data = try? Data(contentsOf: output) else { throw Self.failure(from: flat) }
        messages += Self.messages(in: flat.log).filter { !messages.contains($0) }
        return RenderedModel(mesh: try OFFParser.parse(data), messages: messages, isFlat: true)
    }

    private static var timeoutFailure: CompilerFailure {
        CompilerFailure(errorDescription: "The render took too long and was stopped.")
    }

    private static func failure(from outcome: OpenSCADProcess.Outcome) -> CompilerFailure {
        let lines = messages(in: outcome.log)
        let reason =
            lines.first { $0.hasPrefix("ERROR:") }
            ?? outcome.log.split(whereSeparator: \.isNewline).last.map(String.init)
        return CompilerFailure(
            errorDescription: reason ?? "The compiler exited with status \(outcome.status)."
        )
    }

    /// The lines worth showing, without the statistics.
    static func messages(in log: String) -> [String] {
        let prefixes = ["ERROR:", "WARNING:", "DEPRECATED:", "ECHO:", "TRACE:"]
        var result: [String] = []
        for line in log.split(whereSeparator: \.isNewline)
        where prefixes.contains(where: line.hasPrefix) {
            // The text came from the editor, so its made-up file name only gets in the way.
            result.append(line.replacingOccurrences(of: " in file <stdin>, ", with: ", "))
            if result.count >= 200 { break }
        }
        return result
    }
}
