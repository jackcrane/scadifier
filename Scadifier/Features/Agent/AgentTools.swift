import Foundation
import simd

/// Carries out the assistant's tool calls, on this Mac. Failures are answers the
/// model can act on, never errors thrown at the loop.
final class AgentTools {
    static let maximumRenders = 15

    private let project: any AgentProject
    private let compiler: AgentCompiler?
    private let renderer: AgentRenderer?
    private let cache: ThreadCache
    private let reference: ReferenceDocs

    /// Where to note the compiles and renders of the call being run.
    var trace: AgentTrace?
    var span: AgentTrace.Span?
    private(set) var checkpoints: [Checkpoint]
    var plan: [PlanItem]
    private(set) var verification = Verification()
    private(set) var changedFiles = false
    private(set) var isUnverified = false

    /// The text the task started from, which its line counts are measured against.
    var baseline: String
    /// Called when a change replaces most of the file.
    var onRewrite: () -> Void = {}
    /// The revision the model last saw.
    private var knownRevision: Int?
    private var renders = 0
    private var rejections = 0
    private var editFailures = 0
    private var lastErrors = (text: "", count: 0)

    init(
        project: any AgentProject,
        compiler: AgentCompiler?,
        renderer: AgentRenderer?,
        cache: ThreadCache,
        reference: ReferenceDocs = .bundled,
        checkpoints: [Checkpoint] = [],
        plan: [PlanItem] = []
    ) {
        self.project = project
        self.compiler = compiler
        self.renderer = renderer
        self.cache = cache
        self.reference = reference
        self.checkpoints = checkpoints
        self.plan = plan
        baseline = project.projectText
    }

    private var place: AgentCompiler.Place {
        AgentCompiler.Place(directory: project.projectDirectory, root: project.projectRoot)
    }

    /// Snapshots the project. Returns the checkpoint's id.
    @discardableResult
    func checkpoint() -> String {
        if let last = checkpoints.last, last.text == project.projectText { return last.id }
        let id = "cp_" + UUID().uuidString.prefix(8).lowercased()
        checkpoints.append(Checkpoint(id: id, text: project.projectText))
        if checkpoints.count > 100 { checkpoints.removeFirst(checkpoints.count - 100) }
        return id
    }

    func run(_ call: ToolUse) async -> ToolResult {
        do {
            switch call.name {
            case "list_files": return listFiles()
            case "read_file": return try readFile(call.input)
            case "write_file": return try await writeFile(call.input)
            case "edit_file": return try await editFile(call.input)
            case "compile_model": return try await compileModel(call.input)
            case "render_views": return try await renderViews(call.input)
            case "inspect_geometry": return try await inspect(call.input)
            case "lookup_reference": return reference.lookup(call.input)
            case "update_plan": return updatePlan(call.input)
            case "revert_to_checkpoint": return try revert(call.input)
            case "finish_task": return finish(call.input)
            default: return .error("There is no tool named \(call.name).")
            }
        } catch let failure as ProjectText.Failure {
            return .error(failure.message)
        } catch is CancellationError {
            return .error("Cancelled by user")
        } catch {
            return .error("Internal tool error: \(error.localizedDescription)")
        }
    }

    private func string(_ input: JSONValue, _ key: String) throws -> String {
        guard let value = input[key]?.stringValue else {
            throw ProjectText.Failure(message: "`\(key)` is required.")
        }
        return value
    }

    // MARK: Files

    private func listFiles() -> ToolResult {
        let text = project.projectText
        knownRevision = knownRevision ?? project.projectRevision
        return .json([
            "files": [
                [
                    "path": .string(ProjectText.path), "kind": "scad", "bytes": .int(text.utf8.count),
                    "line_count": .int(ProjectText.lines(of: text).count),
                    "revision": .int(project.projectRevision),
                    "outline": .array(ProjectText.outline(of: text).map(JSONValue.string)),
                ]
            ],
            "entry_file": .string(ProjectText.path),
            "active_file": .string(ProjectText.path),
        ])
    }

    private func readFile(_ input: JSONValue) throws -> ToolResult {
        try ProjectText.check(path: try string(input, "path"))
        let lines = ProjectText.lines(of: project.projectText)
        let first = max(input["start_line"]?.intValue ?? 1, 1)
        let last = min(input["end_line"]?.intValue ?? (first + ProjectText.pageLines - 1), lines.count)
        knownRevision = project.projectRevision
        let header =
            "total_lines: \(lines.count), revision: \(project.projectRevision), truncated: \(last < lines.count)"
        return .text(header + "\n" + ProjectText.numbered(lines, from: first, through: last))
    }

    private func writeFile(_ input: JSONValue) async throws -> ToolResult {
        try ProjectText.check(path: try string(input, "path"))
        let content = try string(input, "content")
        try ProjectText.check(size: content)
        let old = project.projectText
        let isBlank = old.allSatisfy(\.isWhitespace)
        guard isBlank || input["overwrite"]?.boolValue == true else {
            return .error("\(ProjectText.path) exists. Use edit_file, or pass overwrite: true.")
        }
        return try await change(from: old, to: content, note: nil)
    }

    private func editFile(_ input: JSONValue) async throws -> ToolResult {
        try ProjectText.check(path: try string(input, "path"))
        let edits = try (input["edits"]?.arrayValue ?? []).map { edit in
            ProjectText.Edit(
                old: try string(edit, "old_string"),
                new: try string(edit, "new_string"),
                replacesAll: edit["replace_all"]?.boolValue ?? false
            )
        }
        guard !edits.isEmpty else { return .error("`edits` is empty.") }
        let old = project.projectText
        let changedByUser = knownRevision.map { $0 != project.projectRevision } ?? false
        do {
            let new = try ProjectText.apply(edits, to: old)
            try ProjectText.check(size: new)
            editFailures = 0
            let note =
                changedByUser
                ? "File was modified by the user since your last read; verify nearby code." : nil
            return try await change(from: old, to: new, note: note)
        } catch let error as ProjectText.Failure {
            editFailures += 1
            return .error(error.message + (editFailures >= 3 ? "\n" + Self.nudge : ""))
        }
    }

    private static let nudge =
        "You've hit the same error 3 times. Re-read the file, reconsider the approach, or ask the user."

    private func change(from old: String, to new: String, note: String?) async throws -> ToolResult {
        project.replaceProject(with: new)
        changedFiles = true
        if ProjectText.isRewrite(from: old, to: new) { onRewrite() }
        knownRevision = project.projectRevision
        var result: [String: JSONValue] = [
            "revision": .int(project.projectRevision), "checkpoint_id": .string(checkpoint()),
        ]
        result["note"] = note.map(JSONValue.string)
        var nudged = ""
        if let compiler {
            let started = Date.now
            let output = try await compiler.evaluate(new, in: place)
            traceStep("openscad.eval_check", since: started, compiled: output)
            result["diagnostics"] = .array(output.issues.map(\.json))
            if !output.echo.isEmpty { result["echo"] = .array(output.echo.map(JSONValue.string)) }
            nudged = repeatedError(output)
        }
        let region = ProjectText.region(from: old, to: new)
        return .text(JSONValue.object(result).text + "\n" + region + nudged)
    }

    private func traceStep(_ name: String, since start: Date, _ attributes: [String: JSONValue]) {
        guard let trace else { return }
        var child = trace.span(name, parent: span)
        child.start = start
        child.attributes = attributes
        trace.end(child)
    }

    private func traceStep(_ name: String, since start: Date, compiled output: CompileOutput) {
        let kinds = output.issues.map(\.kind).joined(separator: ",")
        traceStep(name, since: start, ["scadifier.compile.issue_kinds": .string(String(kinds.prefix(200)))])
    }

    private func repeatedError(_ output: CompileOutput) -> String {
        let text = output.errors.map(\.message).joined(separator: "\n")
        lastErrors = (text, text == lastErrors.text ? lastErrors.count + 1 : 1)
        return !text.isEmpty && lastErrors.count >= 3 ? "\n" + Self.nudge : ""
    }

    private func revert(_ input: JSONValue) throws -> ToolResult {
        let id = try string(input, "checkpoint_id")
        guard let found = checkpoints.last(where: { $0.id == id }) else {
            return .error(
                "Checkpoint \(id) is not available on this Mac. Checkpoints are kept only where they were made. "
                    + "Work from the current files."
            )
        }
        project.replaceProject(with: found.text)
        changedFiles = true
        knownRevision = project.projectRevision
        return .json([
            "reverted_to": .string(id), "revision": .int(project.projectRevision),
            "checkpoint_id": .string(checkpoint()),
        ])
    }

    // MARK: Geometry

    private func requireCompiler() throws -> AgentCompiler {
        guard let compiler else {
            throw ProjectText.Failure(
                message: "No OpenSCAD compiler is available. Tell the user to choose one in Settings."
            )
        }
        return compiler
    }

    /// The model as it is now, noting what was learned about this revision.
    private func compileCurrent(_ parameters: [String: JSONValue] = [:]) async throws -> CompileOutput {
        let compiler = try requireCompiler()
        let revision = project.projectRevision
        let started = Date.now
        let output = try await compiler.compile(project.projectText, parameters: parameters, in: place)
        traceStep("openscad.compile", since: started, compiled: output)
        // A build with other values says nothing about the file as written.
        if parameters.isEmpty {
            verification.compiledRevision = revision
            verification.compileErrors = output.errors.map(\.message)
        }
        return output
    }

    private func compileModel(_ input: JSONValue) async throws -> ToolResult {
        if let file = input["entry_file"]?.stringValue { try ProjectText.check(path: file) }
        let output = try await compileCurrent(input["parameters"]?.objectValue ?? [:])
        var result: [String: JSONValue] = [
            "status": output.succeeded ? "ok" : "error",
            "issues": .array(output.issues.map(\.json)),
            "echo": .array(output.echo.map(JSONValue.string)),
            "time_ms": .int(output.milliseconds), "backend": "manifold",
            "revision": .int(project.projectRevision),
        ]
        if let mesh = output.mesh { result["geometry"] = await Self.analyze(mesh).summary }
        return ToolResult(
            content: [ContentBlock.text(JSONValue.object(result).text + repeatedError(output))],
            isError: false
        )
    }

    @concurrent
    private static func analyze(_ mesh: Mesh) async -> GeometryAnalyzer {
        GeometryAnalyzer(mesh)
    }

    private func inspect(_ input: JSONValue) async throws -> ToolResult {
        let output = try await compileCurrent()
        guard let mesh = output.mesh, output.succeeded else {
            return .error("The model does not compile: " + JSONValue.array(output.issues.map(\.json)).text)
        }
        let analyzer = await Self.analyze(mesh)
        return .json([
            "checks": .array((input["checks"]?.arrayValue ?? []).map(analyzer.run)),
            "geometry": analyzer.summary,
        ])
    }

    private func renderViews(_ input: JSONValue) async throws -> ToolResult {
        guard let renderer else { return .error("This Mac cannot render.") }
        guard renders < Self.maximumRenders else {
            return .error("The limit of \(Self.maximumRenders) renders for this run is reached.")
        }
        let requested = input["views"]?.arrayValue ?? []
        guard (1...6).contains(requested.count) else { return .error("Give 1 to 6 views.") }
        let compiler = try requireCompiler()
        let started = Date.now
        let revision = project.projectRevision
        let current = try await compileCurrent()
        guard current.succeeded, let mesh = current.mesh else {
            return .error("Compile failed; no images. " + JSONValue.array(current.issues.map(\.json)).text)
        }
        var before: (id: String, text: String, mesh: Mesh)?
        if let id = input["compare_to"]?.stringValue {
            guard let found = checkpoints.last(where: { $0.id == id }) else {
                return .error("Checkpoint \(id) is not available on this Mac.")
            }
            let output = try await compiler.compile(found.text, in: place)
            guard let earlier = output.mesh else { return .error("Checkpoint \(id) does not compile.") }
            before = (id, found.text, earlier)
        }
        renders += 1

        let markers = (input["markers"]?.arrayValue ?? []).compactMap { marker in
            GeometryAnalyzer.vector(marker["point"]).map {
                AgentRenderer.Marker(point: $0, label: marker["label"]?.stringValue ?? "")
            }
        }
        let overlays = AgentRenderer.Overlays(
            axes: input["overlays"]?["axes"]?.boolValue ?? true,
            grid: input["overlays"]?["grid"]?.boolValue ?? true,
            dimensions: input["overlays"]?["dimensions"]?.boolValue ?? true
        )
        let side = min(max(input["tile_px"]?.intValue ?? 768, 384), 1024)
        var framing = (mesh.minimum, mesh.maximum)
        if let before {
            framing = (simd_min(framing.0, before.mesh.minimum), simd_max(framing.1, before.mesh.maximum))
        }

        var tiles: [AgentRenderer.Tile] = []
        for value in requested {
            try Task.checkCancellation()
            var view = AgentRenderer.View()
            view.preset = value["preset"]?.stringValue ?? "iso"
            view.eye = GeometryAnalyzer.vector(value["camera"]?["eye"])
            view.target = GeometryAnalyzer.vector(value["camera"]?["target"])
            view.isOrthographic = value["camera"]?["projection"]?.stringValue.map { $0 == "orthographic" }
            view.zoom = Float(value["camera"]?["zoom"]?.doubleValue ?? 1)
            view.style = value["style"]?.stringValue ?? "shaded_edges"
            view.label = value["label"]?.stringValue

            var sources: [(name: String?, text: String, mesh: Mesh)] = [(nil, project.projectText, mesh)]
            if let before {
                sources = [
                    ("before \(before.id)", before.text, before.mesh), ("after", project.projectText, mesh),
                ]
            }
            for source in sources {
                var shown = source.mesh
                var view = view
                if let section = value["section"], let name = section["axis"]?.stringValue,
                    let axis = ["x", "y", "z"].firstIndex(of: name),
                    let offset = section["offset"]?.doubleValue
                {
                    let keepsAbove = section["keep"]?.stringValue == "above"
                    let cut = try await compiler.section(
                        source.text,
                        axis: axis,
                        offset: offset,
                        keepsAbove: keepsAbove,
                        in: place
                    )
                    guard let part = cut.mesh else {
                        return .error("The section at \(name)=\(offset) leaves nothing.")
                    }
                    shown = part
                    view.section = "section \(name)=\(offset)"
                }
                if let name = source.name { view.label = "\(view.label ?? view.preset) (\(name))" }
                guard
                    let tile = renderer.tile(
                        shown,
                        view: view,
                        framing: framing,
                        markers: markers,
                        overlays: overlays,
                        side: side
                    )
                else { return .error("Rendering failed.") }
                tiles.append(tile)
            }
        }

        let images: [Data]
        if input["layout"]?.stringValue == "separate" {
            images = tiles.compactMap { AgentRenderer.composite([$0]) }
        } else {
            images = AgentRenderer.composite(tiles, columns: before == nil ? nil : 2).map { [$0] } ?? []
        }
        guard !images.isEmpty else { return .error("Rendering failed.") }
        verification.renderedRevision = revision
        traceStep(
            "render.offscreen",
            since: started,
            ["scadifier.render.views": .int(tiles.count), "scadifier.render.tile_px": .int(side)]
        )
        let size = mesh.size
        var lines = tiles.map(\.camera)
        lines.append(
            String(
                format: "bbox min [%.2f, %.2f, %.2f] max [%.2f, %.2f, %.2f] size [%.2f, %.2f, %.2f]",
                mesh.minimum.x,
                mesh.minimum.y,
                mesh.minimum.z,
                mesh.maximum.x,
                mesh.maximum.y,
                mesh.maximum.z,
                size.x,
                size.y,
                size.z
            )
        )
        lines.append("revision \(revision), \(Int(Date.now.timeIntervalSince(started) * 1000)) ms")
        if !current.issues.isEmpty { lines.append(JSONValue.array(current.issues.map(\.json)).text) }
        return ToolResult(
            content: images.map { ContentBlock.image(cache.store(image: $0)) }
                + [ContentBlock.text(lines.joined(separator: "\n"))]
        )
    }

    // MARK: Plan and finish

    private func updatePlan(_ input: JSONValue) -> ToolResult {
        plan = PlanItem.items(from: input)
        return .text("Plan updated: \(plan.count) items.")
    }

    private func finish(_ input: JSONValue) -> ToolResult {
        let problems = FinishGate.problems(
            input,
            revision: project.projectRevision,
            verification: verification,
            plan: plan
        )
        let changes = ProjectText.lineChanges(from: baseline, to: project.projectText)
        let counted: [String: JSONValue] = [
            "lines_added": .int(changes.added), "lines_removed": .int(changes.removed),
        ]
        func accepted(_ more: [String: JSONValue]) -> ToolResult {
            .json(.object(counted.merging(more) { $1 }.merging(["accepted": true]) { $1 }))
        }
        if problems.isEmpty {
            return accepted(["unverified": false])
        }
        rejections += 1
        if rejections > FinishGate.patience {
            isUnverified = true
            return accepted(["unverified": true, "problems": .array(problems.map(JSONValue.string))])
        }
        return .error("Not finished yet:\n- " + problems.joined(separator: "\n- "))
    }
}
