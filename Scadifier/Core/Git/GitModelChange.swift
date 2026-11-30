import Foundation

/// How one `.scad` file differs between two copies of a project, for telling the
/// models worth looking at from the rest.
nonisolated enum GitModelChange: CaseIterable, Sendable {
    // In the order they are listed.
    case geometryAndCode
    case geometry
    case code
    case unchanged

    init(code: Bool, geometry: Bool) {
        self =
            switch (code, geometry) {
            case (true, true): .geometryAndCode
            case (false, true): .geometry
            case (true, false): .code
            case (false, false): .unchanged
            }
    }

    var title: String {
        switch self {
        case .geometryAndCode: String(localized: "Geometry and Code Change")
        case .geometry: String(localized: "Geometry Change")
        case .code: String(localized: "Code Change")
        case .unchanged: String(localized: "No Change")
        }
    }

    /// What can be told from the files alone.
    struct Reading: Equatable, Sendable {
        /// The file's own text differs.
        var code: Bool
        /// It, or something it reads however indirectly, differs, so that what it
        /// builds may. Otherwise there is nothing to build to find out.
        var inputs: Bool
        /// Changes when anything the file builds from does.
        var fingerprint: Int
    }

    /// Reads `path` and all it includes, uses and imports on each side. `original`
    /// is where a renamed file was. A side with no copy of the project is `nil`.
    static func read(_ path: String, original: String? = nil, before: URL?, after: URL?) -> Reading {
        func data(_ root: URL?, _ file: String) -> Data? {
            root.flatMap { try? Data(contentsOf: $0.appending(path: file)) }
        }
        var hasher = Hasher()
        let old = data(before, original ?? path)
        let new = data(after, path)
        var inputs = false
        var seen: Set<String> = []
        var waiting = [path]
        while let file = waiting.popLast() {
            guard seen.insert(file).inserted else { continue }
            let sides = file == path ? [old, new] : [data(before, file), data(after, file)]
            hasher.combine(sides)
            if sides[0] != sides[1] { inputs = true }
            guard (file as NSString).pathExtension.lowercased() == "scad" else { continue }
            for text in sides.compactMap({ $0.flatMap { String(data: $0, encoding: .utf8) } }) {
                waiting += ProjectCheck.references(in: text).compactMap {
                    ProjectCheck.resolve($0, from: file)
                }
            }
        }
        return Reading(code: old != new, inputs: inputs, fingerprint: hasher.finalize())
    }
}
