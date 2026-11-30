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
    /// What has been done to a project's files, over the whole conversation.
    private(set) var changes: [FileChange]
    var plan: [PlanItem]
    private(set) var verification = Verification()
    private(set) var changedFiles = false
    private(set) var isUnverified = false

    /// The text the task started from, which its line counts are measured against.
    var baseline: String
    /// How many changes had been made to the project when the task started.
    var firstChange: Int
    /// Writes to files, the one in front or another.
    private var writes = 0
    /// The files built at `compiled.revision`, with each one's errors.
    private var compiled: (revision: Int, errors: [String: [String]]) = (-1, [:])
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
        changes: [FileChange] = [],
        plan: [PlanItem] = []
    ) {
        self.project = project
        self.compiler = compiler
        self.renderer = renderer
        self.cache = cache
        self.reference = reference
        self.checkpoints = checkpoints
        self.changes = changes
        self.plan = plan
        baseline = project.projectText
        firstChange = changes.count
    }

    /// Goes up with every change to the file in front, and every write the
    /// assistant makes to any other.
    private var revision: Int { project.projectRevision + writes }

    /// What the file in front is called, as the tools know it.
    private var activePath: String { project.folder?.activePath ?? ProjectText.path }

    /// Where a file is compiled from: relative paths in it start at its folder.
    private func place(of path: String) -> AgentCompiler.Place {
        guard let folder = project.folder else {
            return AgentCompiler.Place(directory: project.projectDirectory, root: project.projectRoot)
        }
        return AgentCompiler.Place(
            directory: folder.root.appending(path: path).deletingLastPathComponent(),
            root: folder.root
        )
    }

    /// Snapshots the project. Returns the checkpoint's id.
    @discardableResult
    func checkpoint() -> String {
        let made = project.folder == nil ? nil : changes.count
        if let last = checkpoints.last, last.text == project.projectText, last.changes == made {
            return last.id
        }
        let id = "cp_" + UUID().uuidString.prefix(8).lowercased()
        checkpoints.append(Checkpoint(id: id, text: project.projectText, changes: made))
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
            case "open_file": return try openFile(call.input)
            case "move_file": return try moveFile(call.input)
            case "validate_project": return try await validateProject()
            case "convert_to_project": return convertToProject(call.input)
            case "compile_model": return try await compileModel(call.input)
            case "render_views": return try await renderViews(call.input)
            case "inspect_geometry": return try await inspect(call.input)
            case "lookup_reference": return reference.lookup(call.input)
            case "update_plan": return updatePlan(call.input)
            case "revert_to_checkpoint": return try revert(call.input)
            case "finish_task": return finish(call.input)
            case let name where name.hasPrefix("git_"): return try await runGit(call)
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

    // MARK: Git

    private func runGit(_ call: ToolUse) async throws -> ToolResult {
        guard let git = project.git else {
            return .error("Git works only in a project folder. convert_to_project can make one.")
        }
        let result = try await AgentGitTools(git: git).run(call)
        if result.wroteFiles {
            // What was compiled or rendered may no longer be what is there.
            writes += 1
            knownRevision = nil
        }
        if result.needsChecking { changedFiles = true }
        return result.answer
    }

    private func string(_ input: JSONValue, _ key: String) throws -> String {
        guard let value = input[key]?.stringValue else {
            throw ProjectText.Failure(message: "`\(key)` is required.")
        }
        return value
    }

    // MARK: Files

    /// The path a call names, checked against what there is.
    private func existing(_ input: JSONValue, _ key: String = "path") throws -> String {
        let path = try string(input, key)
        guard let folder = project.folder else {
            try ProjectText.check(path: path)
            return path
        }
        if let problem = ProjectCheck.problem(withPath: path) { throw ProjectText.Failure(message: problem) }
        guard path == folder.activePath || folder.text(of: path) != nil else {
            throw ProjectText.Failure(message: "No such text file: \(path). list_files shows what there is.")
        }
        return path
    }

    private func text(of path: String) -> String {
        guard let folder = project.folder, path != folder.activePath else { return project.projectText }
        return folder.text(of: path) ?? ""
    }

    private func listFiles() -> ToolResult {
        knownRevision = knownRevision ?? revision
        func describe(_ path: String, _ text: String) -> [String: JSONValue] {
            [
                "path": .string(path), "kind": "scad", "bytes": .int(text.utf8.count),
                "line_count": .int(ProjectText.lines(of: text).count),
            ]
        }
        guard let folder = project.folder else {
            let text = project.projectText
            var file = describe(ProjectText.path, text)
            file["outline"] = .array(ProjectText.outline(of: text).map(JSONValue.string))
            return .json([
                "project": "single_file", "files": [.object(file)], "revision": .int(revision),
                "active_file": .string(ProjectText.path),
            ])
        }
        let files = folder.files()
        // A big project's outlines would bury the list; read_file has them all.
        let outlines = files.count(where: \.isSource) <= 30
        let listed = files.map { file -> JSONValue in
            guard file.isSource, let text = folder.text(of: file.path) else {
                return ["path": .string(file.path), "kind": "asset", "bytes": .int(file.bytes)]
            }
            var value = describe(file.path, text)
            value["reads"] = .array(ProjectCheck.references(in: text).map(JSONValue.string))
            if outlines { value["outline"] = .array(ProjectText.outline(of: text).map(JSONValue.string)) }
            if folder.hasUnsavedChanges(file.path) { value["unsaved_changes"] = true }
            return .object(value)
        }
        return .json([
            "project": "folder", "name": .string(folder.name), "files": .array(listed),
            "revision": .int(revision), "active_file": .string(folder.activePath),
        ])
    }

    private func readFile(_ input: JSONValue) throws -> ToolResult {
        let path = try existing(input)
        let lines = ProjectText.lines(of: text(of: path))
        let first = max(input["start_line"]?.intValue ?? 1, 1)
        let last = min(input["end_line"]?.intValue ?? (first + ProjectText.pageLines - 1), lines.count)
        knownRevision = revision
        var header = "total_lines: \(lines.count), revision: \(revision), truncated: \(last < lines.count)"
        if project.folder?.hasUnsavedChanges(path) == true {
            header += ", unsaved_changes: true (other files that read it see the saved version)"
        }
        return .text(header + "\n" + ProjectText.numbered(lines, from: first, through: last))
    }

    private func writeFile(_ input: JSONValue) async throws -> ToolResult {
        let path = try string(input, "path")
        let content = try string(input, "content")
        try ProjectText.check(size: content)
        var old: String?
        if let folder = project.folder {
            if let problem = ProjectCheck.problem(withPath: path) { return .error(problem) }
            guard (path as NSString).pathExtension.lowercased() == "scad" else {
                return .error("Only .scad files can be written.")
            }
            old = path == folder.activePath ? project.projectText : folder.text(of: path)
        } else {
            guard path == ProjectText.path else {
                return .error(
                    "There is no project folder, so the only file is \(ProjectText.path). "
                        + "To add files, call convert_to_project first."
                )
            }
            old = project.projectText
        }
        let isBlank = old?.allSatisfy(\.isWhitespace) ?? true
        guard isBlank || input["overwrite"]?.boolValue == true else {
            return .error("\(path) exists. Use edit_file, or pass overwrite: true.")
        }
        return try await change(path, from: old, to: content, note: nil)
    }

    private func editFile(_ input: JSONValue) async throws -> ToolResult {
        let path = try existing(input)
        let edits = try (input["edits"]?.arrayValue ?? []).map { edit in
            ProjectText.Edit(
                old: try string(edit, "old_string"),
                new: try string(edit, "new_string"),
                replacesAll: edit["replace_all"]?.boolValue ?? false
            )
        }
        guard !edits.isEmpty else { return .error("`edits` is empty.") }
        let old = text(of: path)
        let changedByUser = knownRevision.map { $0 != revision } ?? false
        do {
            let new = try ProjectText.apply(edits, to: old)
            try ProjectText.check(size: new)
            editFailures = 0
            let note =
                changedByUser
                ? "File was modified by the user since your last read; verify nearby code." : nil
            return try await change(path, from: old, to: new, note: note)
        } catch let error as ProjectText.Failure {
            editFailures += 1
            return .error(error.message + (editFailures >= 3 ? "\n" + Self.nudge : ""))
        }
    }

    private func openFile(_ input: JSONValue) throws -> ToolResult {
        guard let folder = project.folder else {
            return .error("There is no project folder: the one file is already open.")
        }
        let path = try existing(input)
        folder.show(path)
        return .text(
            "\(path) is now in front for the user. The file this task is about is still \(folder.activePath)."
        )
    }

    private func moveFile(_ input: JSONValue) throws -> ToolResult {
        guard let folder = project.folder else {
            return .error("There is no project folder. Call convert_to_project first.")
        }
        let path = try existing(input)
        let destination = try string(input, "new_path")
        guard path != folder.activePath else {
            return .error(
                "The file this task is about cannot be moved. The user can rename it in the sidebar."
            )
        }
        guard (path as NSString).pathExtension.lowercased() == "scad",
            (destination as NSString).pathExtension.lowercased() == "scad"
        else { return .error("Only .scad files can be moved.") }
        let before = folder.sources()
        try folder.move(path, to: destination)
        // The move may have rewritten the paths in other files too.
        let after = folder.sources()
        let altered = Set(before.keys).union(after.keys).sorted().filter { before[$0] != after[$0] }
        changes += altered.map { FileChange(path: $0, before: before[$0], after: after[$0]) }
        changedFiles = true
        writes += 1
        knownRevision = revision
        return .json([
            "moved": .string(destination),
            "references_updated_in": .array(
                altered.filter { $0 != path && $0 != destination }.map(JSONValue.string)
            ),
            "revision": .int(revision), "checkpoint_id": .string(checkpoint()),
        ])
    }

    private func convertToProject(_ input: JSONValue) -> ToolResult {
        guard project.folder == nil else { return .error("This is already a project folder.") }
        guard project.convertToProject(suggesting: input["name"]?.stringValue), let folder = project.folder
        else {
            return .error(
                "The file was not converted: the user cancelled, or it could not be moved. "
                    + "Carry on in the one file and do not ask again."
            )
        }
        writes += 1
        knownRevision = revision
        return .json([
            "converted": true, "project_name": .string(folder.name),
            "active_file": .string(folder.activePath),
            "files": .array(folder.files().map { .string($0.path) }),
            "note": "Use these paths from now on. New files can be created with write_file.",
        ])
    }

    private func validateProject() async throws -> ToolResult {
        guard let folder = project.folder else {
            return .error("There is no project folder to validate. Use compile_model.")
        }
        let sources = folder.sources()
        let files = folder.files().map(\.path)
        let roots = Set([folder.activePath, "main.scad"]).filter { sources[$0] != nil }.sorted()
        let reached = ProjectCheck.reached(from: roots, in: sources)
        var result: [String: JSONValue] = [
            "missing_references": .array(
                ProjectCheck.missing(in: sources, files: files).map {
                    ["file": .string($0.file), "reference": .string($0.reference)]
                }
            ),
            "cycles": .array(ProjectCheck.cycles(in: sources).map { .array($0.map(JSONValue.string)) }),
            "not_read_by": [
                "roots": .array(roots.map(JSONValue.string)),
                "files": .array(sources.keys.filter { !reached.contains($0) }.sorted().map(JSONValue.string)),
            ],
        ]
        if let compiler {
            let limit = 40
            var broken: [JSONValue] = []
            for path in sources.keys.sorted().prefix(limit) {
                try Task.checkCancellation()
                let output = try await compiler.evaluate(sources[path] ?? "", in: place(of: path))
                // A file of definitions builds nothing by itself, which is as it should be.
                let errors = output.errors.filter { $0.kind != "empty_geometry" }
                if !errors.isEmpty {
                    broken.append(["file": .string(path), "issues": .array(errors.map { $0.json(in: path) })])
                }
            }
            result["errors"] = .array(broken)
            if sources.count > limit { result["unchecked_files"] = .int(sources.count - limit) }
        }
        return .json(.object(result))
    }

    private static let nudge =
        "You've hit the same error 3 times. Re-read the file, reconsider the approach, or ask the user."

    private func change(_ path: String, from old: String?, to new: String, note: String?) async throws
        -> ToolResult
    {
        let isActive = path == activePath
        if let folder = project.folder {
            // What compiling the file in front would refuse is not to be written into another.
            if let refusal = AgentCompiler.forbiddenReference(in: new, from: place(of: path)) {
                return .error(refusal)
            }
            try folder.write(new, to: path)
            changes.append(FileChange(path: path, before: old, after: new))
        } else {
            project.replaceProject(with: new)
        }
        writes += 1
        changedFiles = true
        if isActive, ProjectText.isRewrite(from: old ?? "", to: new) { onRewrite() }
        knownRevision = revision
        var result: [String: JSONValue] = [
            "path": .string(path), "revision": .int(revision), "checkpoint_id": .string(checkpoint()),
        ]
        if project.folder != nil { result["saved"] = true }
        result["note"] = note.map(JSONValue.string)
        var nudged = ""
        if let compiler {
            let started = Date.now
            let output = try await compiler.evaluate(new, in: place(of: path))
            traceStep("openscad.eval_check", since: started, compiled: output)
            result["diagnostics"] = .array(output.issues.map { $0.json(in: path) })
            if !output.echo.isEmpty { result["echo"] = .array(output.echo.map(JSONValue.string)) }
            nudged = repeatedError(output)
        }
        let region = ProjectText.region(from: old ?? "", to: new)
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
        var skipped: [String] = []
        if let folder = project.folder {
            let result = folder.restore(found, undoing: changes)
            changes += result.made
            skipped = result.skipped
        } else {
            project.replaceProject(with: found.text)
        }
        writes += 1
        changedFiles = true
        knownRevision = revision
        var answer: [String: JSONValue] = [
            "reverted_to": .string(id), "revision": .int(revision), "checkpoint_id": .string(checkpoint()),
        ]
        if !skipped.isEmpty {
            answer["left_as_is_because_changed_since"] = .array(skipped.map(JSONValue.string))
        }
        return .json(.object(answer))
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

    /// The file a call is to build: the one it names, or the one in front.
    private func entry(_ input: JSONValue) throws -> String {
        input["entry_file"]?.stringValue == nil ? activePath : try existing(input, "entry_file")
    }

    /// A file as it is now, noting what was learned about this revision.
    private func compileCurrent(
        _ entry: String,
        _ parameters: [String: JSONValue] = [:]
    ) async throws -> CompileOutput {
        let compiler = try requireCompiler()
        let built = revision
        let started = Date.now
        let output = try await compiler.compile(
            text(of: entry),
            parameters: parameters,
            in: place(of: entry)
        )
        traceStep("openscad.compile", since: started, compiled: output)
        // A build with other values says nothing about the file as written, and a
        // file of definitions building nothing is not at fault.
        let isLibrary =
            entry != activePath && output.errors.allSatisfy { $0.kind == "empty_geometry" }
            && !output.errors.isEmpty
        if parameters.isEmpty, !isLibrary {
            if compiled.revision != built { compiled = (built, [:]) }
            compiled.errors[entry] = output.errors.map(\.message)
            verification.compiledRevision = built
            verification.compileErrors = compiled.errors.keys.sorted().flatMap { compiled.errors[$0] ?? [] }
        }
        return output
    }

    private func compileModel(_ input: JSONValue) async throws -> ToolResult {
        let entry = try entry(input)
        let output = try await compileCurrent(entry, input["parameters"]?.objectValue ?? [:])
        var result: [String: JSONValue] = [
            "status": output.succeeded ? "ok" : "error",
            "entry_file": .string(entry),
            "issues": .array(output.issues.map { $0.json(in: entry) }),
            "echo": .array(output.echo.map(JSONValue.string)),
            "time_ms": .int(output.milliseconds), "backend": "manifold",
            "revision": .int(revision),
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
        let entry = try entry(input)
        let output = try await compileCurrent(entry)
        guard let mesh = output.mesh, output.succeeded else {
            return .error(
                "The model does not compile: "
                    + JSONValue.array(output.issues.map { $0.json(in: entry) }).text
            )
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
        let revision = revision
        let entry = try entry(input)
        let place = place(of: entry)
        let source = text(of: entry)
        let current = try await compileCurrent(entry)
        guard current.succeeded, let mesh = current.mesh else {
            return .error(
                "Compile failed; no images. "
                    + JSONValue.array(current.issues.map { $0.json(in: entry) }).text
            )
        }
        var before: (id: String, text: String, mesh: Mesh)?
        if let id = input["compare_to"]?.stringValue {
            guard let found = checkpoints.last(where: { $0.id == id }) else {
                return .error("Checkpoint \(id) is not available on this Mac.")
            }
            var earlierText = found.text
            if project.folder != nil {
                // Only the entry file's own past can be rebuilt: what it reads is read
                // from disk, as it is now.
                let since = FileChange.net(changes.dropFirst(found.changes ?? 0))
                guard since.allSatisfy({ $0.path == entry }) else {
                    return .error(
                        "Other files changed since \(id), so it cannot be rebuilt. Render without compare_to."
                    )
                }
                guard entry == activePath || !since.isEmpty else {
                    return .error("\(entry) is unchanged since \(id).")
                }
                if entry != activePath { earlierText = since.first?.before ?? "" }
            }
            let output = try await compiler.compile(earlierText, in: place)
            guard let earlier = output.mesh else { return .error("Checkpoint \(id) does not compile.") }
            before = (id, earlierText, earlier)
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

            var sources: [(name: String?, text: String, mesh: Mesh)] = [(nil, source, mesh)]
            if let before {
                sources = [
                    ("before \(before.id)", before.text, before.mesh), ("after", source, mesh),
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
        if project.folder != nil { lines.append("entry file \(entry)") }
        if !current.issues.isEmpty {
            lines.append(JSONValue.array(current.issues.map { $0.json(in: entry) }).text)
        }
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

    /// What is wrong with the way the changed files fit into the project.
    private func projectProblems() -> [String] {
        guard let folder = project.folder else { return [] }
        let sources = folder.sources()
        let changed = FileChange.net(changes.dropFirst(firstChange)).map(\.path).filter { sources[$0] != nil }
        var problems: [String] = []
        let missing = ProjectCheck.missing(in: sources, files: folder.files().map(\.path))
            .filter { changed.contains($0.file) }
        if !missing.isEmpty {
            problems.append(
                "References that lead nowhere: "
                    + missing.prefix(5).map { "\($0.file) reads \($0.reference)" }.joined(separator: "; ")
            )
        }
        let built = compiled.revision == revision ? Array(compiled.errors.keys) : []
        let reached = ProjectCheck.reached(from: built, in: sources)
        let unbuilt = changed.filter { !reached.contains($0) }
        if !unbuilt.isEmpty, !built.isEmpty {
            problems.append(
                "Nothing you compiled reads \(unbuilt.joined(separator: ", ")). Compile a file that does, "
                    + "or the file itself with entry_file."
            )
        }
        return problems
    }

    private func finish(_ input: JSONValue) -> ToolResult {
        let problems =
            FinishGate.problems(input, revision: revision, verification: verification, plan: plan)
            + projectProblems()
        var changes = ProjectText.lineChanges(from: baseline, to: project.projectText)
        if project.folder != nil {
            changes = FileChange.net(self.changes.dropFirst(firstChange)).reduce(into: (0, 0)) {
                total,
                change in
                let lines = ProjectText.lineChanges(from: change.before ?? "", to: change.after ?? "")
                total.0 += lines.added
                total.1 += lines.removed
            }
        }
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
