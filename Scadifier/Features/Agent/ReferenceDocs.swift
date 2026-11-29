import Foundation

/// The bundled OpenSCAD reference, for the built-ins of the bundled version.
nonisolated struct ReferenceDocs: Sendable {
    struct Entry: Decodable, Sendable {
        var name: String
        var signature: String
        var description: String
        var example: String
    }

    var entries: [Entry]

    static let bundled = ReferenceDocs(
        entries: Bundle.main.url(forResource: "OpenSCADReference", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    )

    func lookup(_ input: JSONValue) -> ToolResult {
        let query = (input["query"]?.stringValue ?? "").lowercased()
        // No libraries ship with the app, and it finds none.
        guard input["kind"]?.stringValue != "library", !query.isEmpty else {
            return .text("No match. Do not use this name.")
        }
        let words = query.split { !$0.isLetter && !$0.isNumber && $0 != "_" && $0 != "$" }.map(String.init)
        var found = entries.filter { words.contains($0.name.lowercased()) }
        if found.isEmpty {
            found = entries.filter {
                $0.name.lowercased().contains(query) || $0.description.lowercased().contains(query)
            }
        }
        guard !found.isEmpty else { return .text("No match. Do not use this name.") }
        return .text(
            found.prefix(6).map { entry in
                "\(entry.signature)\n\(entry.description)\nExample: \(entry.example)"
            }.joined(separator: "\n\n")
        )
    }
}
