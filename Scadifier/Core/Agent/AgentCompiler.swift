import CryptoKit
import Foundation
import simd

nonisolated struct CompileIssue: Sendable, Equatable {
    var severity: DiagnosticSeverity
    var line: Int?
    var file: String?
    var message: String
    var kind: String
    var hint: String?

    var json: JSONValue { json(in: ProjectText.path) }

    /// - Parameter source: the file that was compiled, meant when no other is named.
    func json(in source: String) -> JSONValue {
        var value: [String: JSONValue] = [
            "severity": severity == .error ? "error" : "warning",
            "file": .string(file ?? source), "message": .string(message),
        ]
        value["line"] = line.map(JSONValue.int)
        value["hint"] = hint.map(JSONValue.string)
        return .object(value)
    }

    /// Warnings that mark made-up code are reported as errors.
    static func classify(_ report: CompilerDiagnostic) -> CompileIssue {
        let rules: [(String, String, String?)] = [
            ("Ignoring unknown module", "unknown_module", "Use lookup_reference to check the name."),
            ("Ignoring unknown function", "unknown_function", "Use lookup_reference to check the name."),
            ("Ignoring unknown variable", "unknown_variable", "Define it, or check its spelling and scope."),
            ("Current top level object is empty", "empty_geometry", "Nothing is left to build."),
            ("Assertion", "assert_failed", nil),
            ("not a valid 2-manifold", "non_manifold", "Make touching parts overlap by a small epsilon."),
            ("manifold", "non_manifold", nil),
            ("undefined operation", "other", "A value in this expression is undef or of the wrong type."),
            ("syntax error", "syntax", nil),
            ("Parser error", "syntax", nil),
        ]
        let rule = rules.first { report.message.localizedCaseInsensitiveContains($0.0) }
        return CompileIssue(
            severity: rule == nil ? report.severity : .error,
            line: report.line,
            file: report.otherFile,
            message: report.message,
            kind: rule?.1 ?? "other",
            hint: rule?.2
        )
    }
}

nonisolated struct CompileOutput: Sendable {
    var issues: [CompileIssue] = []
    var echo: [String] = []
    /// `nil` when only the program was evaluated, or nothing could be built.
    var mesh: Mesh?
    var milliseconds = 0

    var errors: [CompileIssue] { issues.filter { $0.severity == .error } }
    var succeeded: Bool { errors.isEmpty }
}

/// Runs OpenSCAD for the agent, with limits and with remembered results.
actor AgentCompiler {
    static let timeout = Duration.seconds(60)

    private let executable: URL
    private var cache: [String: CompileOutput] = [:]

    init(executable: URL) {
        self.executable = executable
    }

    /// A quick check: the program is evaluated, but no geometry is built.
    func evaluate(_ source: String, in place: Place = Place()) async throws -> CompileOutput {
        try await run(source, defines: [], geometry: false, in: place)
    }

    func compile(
        _ source: String,
        parameters: [String: JSONValue] = [:],
        in place: Place = Place()
    ) async throws -> CompileOutput {
        try await run(source, defines: try Self.defines(parameters), geometry: true, in: place)
    }

    /// The model with everything past a plane removed. OpenSCAD does the cutting,
    /// so the cut face is exact, and takes the cutter's color.
    func section(
        _ source: String,
        axis: Int,
        offset: Double,
        keepsAbove: Bool,
        in place: Place = Place()
    ) async throws -> CompileOutput {
        let folder = try Self.scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let tree = folder.appending(path: "model.csg")
        let process = OpenSCADProcess(executable: executable, timeout: Self.timeout)
        _ = try await process.run(["-o", tree.path, "-"], source: source, directory: place.directory)
        guard let csg = try? String(contentsOf: tree, encoding: .utf8) else {
            return try await compile(source, in: place)
        }
        let far = 10_000.0
        var origin = [-far, -far, -far]
        var size = [2 * far, 2 * far, 2 * far]
        origin[axis] = keepsAbove ? offset - far : offset
        size[axis] = far
        let program = """
            difference() {
                union() {
                \(csg)
                }
                color([1, 0.45, 0]) translate(\(origin)) cube(\(size));
            }
            """
        return try await run(program, defines: [], geometry: true, in: place)
    }

    private func run(
        _ source: String,
        defines: [String],
        geometry: Bool,
        in place: Place
    ) async throws -> CompileOutput {
        if let reason = Self.forbiddenReference(in: source, from: place) {
            return CompileOutput(issues: [
                CompileIssue(severity: .error, message: reason, kind: "other")
            ])
        }
        let key =
            SHA256.hash(data: Data((source + "\u{0}" + defines.joined(separator: "\u{0}")).utf8))
            .description + (geometry ? "g" : "e")
        // What reads other files may differ though its own text does not.
        let isRepeatable = place.directory == nil || !source.contains(/\b(include|use|import|surface)\b/)
        if isRepeatable, let cached = cache[key] { return cached }

        let folder = try Self.scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let output = folder.appending(path: geometry ? "model.off" : "model.csg")
        let started = ContinuousClock.now
        let outcome = try await OpenSCADProcess(executable: executable, timeout: Self.timeout)
            .run(["-o", output.path] + defines + ["-"], source: source, directory: place.directory)

        var result = CompileOutput()
        result.issues = OpenSCADOutputParser.parse(outcome.log).map(CompileIssue.classify)
        result.echo = outcome.log.split(whereSeparator: \.isNewline)
            .filter { $0.hasPrefix("ECHO:") }.prefix(50).map(String.init)
        let elapsed = ContinuousClock.now - started
        result.milliseconds =
            Int(elapsed.components.seconds * 1000)
            + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)

        func fail(_ message: String, _ kind: String, _ hint: String? = nil) {
            result.issues.append(CompileIssue(severity: .error, message: message, kind: kind, hint: hint))
        }
        if outcome.timedOut {
            fail(
                "OpenSCAD ran past 60 seconds and was stopped.",
                "other",
                "Lower $fn, simplify minkowski or hull, or build less at once."
            )
            return result
        }
        if geometry {
            if let data = try? Data(contentsOf: output), let mesh = try? OFFParser.parse(data), !mesh.isEmpty
            {
                result.mesh = mesh
            } else if outcome.log.contains("not a 3D object") {
                fail("The model is 2D only.", "other", "Extrude it with linear_extrude or rotate_extrude.")
            } else if !result.issues.contains(where: { $0.severity == .error }) {
                fail("Current top level object is empty.", "empty_geometry", "Nothing is left to build.")
            }
        }
        if result.errors.isEmpty, outcome.status != 0 {
            fail("OpenSCAD failed with status \(outcome.status).", "other")
        }
        if cache.count > 20 { cache = [:] }
        if isRepeatable { cache[key] = result }
        return result
    }

    /// Why a program may not be run: it reads a file from outside the project.
    nonisolated static func forbiddenReference(in source: String, from place: Place = Place()) -> String? {
        // Comments do not count.
        let code = source.replacing(/\/\*[\s\S]*?\*\/|\/\/[^\n]*/, with: " ")
        var paths = code.matches(of: /\b(?:include|use)\s*<([^>]*)>/).map { String($0.1) }
        for call in code.matches(of: /\b(?:import|surface)\s*\(\s*(?:file\s*=\s*)?([^,)]*)/) {
            let argument = call.1.trimmingCharacters(in: .whitespaces)
            // A computed name cannot be checked.
            guard argument.hasPrefix("\""), argument.hasSuffix("\""), argument.count > 1 else {
                return "import and surface need a literal file name."
            }
            paths.append(String(argument.dropFirst().dropLast()))
        }
        let outside = paths.first {
            $0.hasPrefix("/") || $0.hasPrefix("~")
                || $0.split(separator: "/").contains("..") && !place.holds($0)
        }
        return outside.map { "Refused: “\($0)” is outside the project and the library path." }
    }

    /// Where a program is run from, and the project folder it belongs to.
    nonisolated struct Place: Sendable {
        var directory: URL?
        var root: URL?

        /// Whether a relative path written there stays inside the project.
        func holds(_ path: String) -> Bool {
            guard let directory, let root else { return false }
            let target = directory.appending(path: path).standardizedFileURL.path
            return target.hasPrefix(root.standardizedFileURL.path + "/")
        }
    }

    /// `-D name=value` arguments for parameter overrides.
    nonisolated static func defines(_ parameters: [String: JSONValue]) throws -> [String] {
        try parameters.sorted { $0.key < $1.key }.flatMap { name, value in
            guard name.wholeMatch(of: /\$?[A-Za-z_]\w*/) != nil else {
                throw ProjectText.Failure(message: "Not a parameter name: \(name)")
            }
            return ["-D", "\(name)=\(literal(value))"]
        }
    }

    nonisolated static func literal(_ value: JSONValue) -> String {
        switch value {
        case .null: "undef"
        case .bool(let value): String(value)
        case .int(let value): String(value)
        case .double(let value): String(value)
        case .string(let value):
            "\""
                + value.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")
                .replacing("\n", with: "\\n") + "\""
        case .array(let values): "[" + values.map(literal).joined(separator: ",") + "]"
        case .object: "undef"
        }
    }

    private static func scratchFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "agent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
