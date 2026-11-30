import Foundation

/// How the files of a project read one another, and what is wrong with that.
/// Paths are from the project folder, and compared without regard to capitals, as
/// the usual Mac disk does.
nonisolated enum ProjectCheck {
    struct Missing: Equatable {
        var file: String
        var reference: String
    }

    /// Why `path` may not name a file of the project; `nil` if it may.
    static func problem(withPath path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        if path.hasPrefix("/") || path.hasPrefix("~") || parts.contains("..") {
            return "Paths are from the project folder and stay inside it."
        }
        if parts.contains(where: { $0.isEmpty || $0.hasPrefix(".") || $0.contains(":") }) {
            return "Not a usable path: \(path)"
        }
        return nil
    }

    /// What a program names: with `include` and `use`, and with `import` and
    /// `surface` when the name is written out.
    static func references(in text: String) -> [String] {
        let code = text.replacing(/\/\*[\s\S]*?\*\/|\/\/[^\n]*/, with: " ")
        let imports = code.matches(of: /\b(?:import|surface)\s*\(\s*(?:file\s*=\s*)?"([^"\n]*)"/)
            .map { String($0.1) }
        return SourceReferences.references(in: text).map(\.path) + imports
    }

    /// The file that `reference`, written in `file`, names; `nil` if that is outside
    /// the project.
    static func resolve(_ reference: String, from file: String) -> String? {
        guard !reference.hasPrefix("/") else { return nil }
        var parts = file.split(separator: "/").dropLast().map(String.init)
        for part in reference.split(separator: "/") where part != "." {
            if part != ".." {
                parts.append(String(part))
            } else if parts.popLast() == nil {
                return nil
            }
        }
        return parts.joined(separator: "/")
    }

    /// References that lead to none of `files`.
    static func missing(in sources: [String: String], files: [String]) -> [Missing] {
        let known = Set(files.map { $0.lowercased() })
        return sources.keys.sorted().flatMap { file in
            references(in: sources[file] ?? "")
                .filter { resolve($0, from: file).map { !known.contains($0.lowercased()) } ?? true }
                .map { Missing(file: file, reference: $0) }
        }
    }

    /// The sources each source reads.
    private static func graph(_ sources: [String: String]) -> [String: [String]] {
        let names = Dictionary(sources.keys.map { ($0.lowercased(), $0) }) { first, _ in first }
        return Dictionary(
            uniqueKeysWithValues: sources.map { file, text in
                (
                    file,
                    references(in: text).compactMap {
                        resolve($0, from: file).flatMap { names[$0.lowercased()] }
                    }
                )
            }
        )
    }

    /// The files in `roots` and everything they read, however indirectly.
    static func reached(from roots: [String], in sources: [String: String]) -> Set<String> {
        let graph = graph(sources)
        var found: Set<String> = []
        var waiting = roots.filter { sources[$0] != nil }
        while let file = waiting.popLast() {
            if found.insert(file).inserted { waiting += graph[file] ?? [] }
        }
        return found
    }

    /// Chains of files that come back round to their start.
    static func cycles(in sources: [String: String]) -> [[String]] {
        let graph = graph(sources)
        var done: Set<String> = []
        var trail: [String] = []
        var found: [[String]] = []
        func visit(_ file: String) {
            if let start = trail.firstIndex(of: file) {
                found.append(Array(trail[start...]) + [file])
                return
            }
            guard !done.contains(file) else { return }
            trail.append(file)
            for next in graph[file] ?? [] { visit(next) }
            trail.removeLast()
            done.insert(file)
        }
        for file in sources.keys.sorted() { visit(file) }
        return found
    }
}
