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

/// How a thickness grid is colored: red at a wall, through yellow, to green as far
/// from one as the model gets.
nonisolated enum ThicknessColors {
    static let stops: [SIMD3<Float>] = [
        SIMD3(0.90, 0.16, 0.16), SIMD3(0.98, 0.82, 0.12), SIMD3(0.16, 0.72, 0.30),
    ]

    /// Every cube of the grid, x changing fastest: its distance as a share of the
    /// largest, from 0 to `UInt16.max`. Cubes outside the model are 0.
    static func values(of grid: ThicknessGrid) -> [UInt16] {
        let counts = SIMD3<Int>(truncatingIfNeeded: grid.counts)
        var values = [UInt16](repeating: 0, count: counts.x * counts.y * counts.z)
        guard grid.maximumDistance > 0 else { return values }
        for cell in grid.cells {
            let index = SIMD3<Int>(truncatingIfNeeded: cell.index)
            let share = min(max(cell.distance / grid.maximumDistance, 0), 1)
            values[(index.z * counts.y + index.y) * counts.x + index.x] =
                UInt16((share * Float(UInt16.max)).rounded())
        }
        return values
    }
}
