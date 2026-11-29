import simd

/// Where a section view cuts the model.
nonisolated struct SectionCut: Sendable, Equatable {
    enum Axis: Int, CaseIterable, Identifiable, Sendable {
        case x, y, z

        var id: Self { self }
        var title: String { ["X", "Y", "Z"][rawValue] }
    }

    var axis = Axis.x
    /// Where the cut is along `axis`, in the model's own units.
    var position: Float = 0
    /// Keeps what is above the cut instead of what is below it.
    var isFlipped = false
    /// Shows nothing but the cut face.
    var isSliceOnly = false

    /// What is kept is where `dot(plane.xyz, point) + plane.w` is not negative.
    var plane: SIMD4<Float> {
        var plane = SIMD4<Float>()
        plane[axis.rawValue] = isFlipped ? 1 : -1
        plane.w = isFlipped ? -position : position
        return plane
    }
}

/// How a thickness grid is colored: red where the wall is thinnest, through yellow,
/// to green at the thickest the model gets.
nonisolated enum ThicknessColors {
    static let stops: [SIMD3<Float>] = [
        SIMD3(0.90, 0.16, 0.16), SIMD3(0.98, 0.82, 0.12), SIMD3(0.16, 0.72, 0.30),
    ]

    /// Every cube of the grid, x changing fastest: its thickness as a share of the
    /// largest, and whether it has one. Blending both and dividing the first by the
    /// second keeps cubes outside the model from thinning the surface's color.
    static func texels(of grid: ThicknessGrid) -> [SIMD2<UInt16>] {
        let largest = max(grid.maximumThickness, .leastNormalMagnitude)
        return grid.field.map { thickness in
            guard thickness > 0 else { return SIMD2(0, 0) }
            let share = min(thickness / largest, 1)
            return SIMD2(UInt16((share * Float(UInt16.max)).rounded()), .max)
        }
    }
}
