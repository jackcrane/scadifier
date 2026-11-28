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

    var title: LocalizedStringKey {
        switch self {
        case .shadedWithEdges: "Shaded with Edges"
        case .shaded: "Shaded"
        case .outline: "Outline"
        case .hiddenLines: "Hidden Lines"
        case .wireframe: "Wireframe"
        case .xray: "X-Ray"
        case .overhangs: "Overhangs"
        }
    }
}
