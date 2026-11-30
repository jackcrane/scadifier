import SwiftUI

/// How the 3D viewer draws the model.
nonisolated enum RenderStyle: String, CaseIterable, Identifiable, Sendable {
    /// Lit surfaces in the program's colors, with their edges drawn. The default.
    case shadedWithEdges
    case shaded
    /// Only the edges that can be seen.
    case outline
    /// Visible edges solid, the ones behind surfaces dashed.
    case hiddenLines
    /// Every triangle of the mesh.
    case wireframe
    /// See-through surfaces, showing what is inside.
    case xray
    /// Marks what would need support when 3D printed upright.
    case overhangs

    var id: Self { self }

    var title: LocalizedStringKey { LocalizedStringKey(name) }

    /// The title as plain text, for searching.
    var name: String {
        switch self {
        case .shadedWithEdges: String(localized: "Shaded with Edges")
        case .shaded: String(localized: "Shaded")
        case .outline: String(localized: "Outline")
        case .hiddenLines: String(localized: "Hidden Lines")
        case .wireframe: String(localized: "Wireframe")
        case .xray: String(localized: "X-Ray")
        case .overhangs: String(localized: "Overhangs")
        }
    }
}
