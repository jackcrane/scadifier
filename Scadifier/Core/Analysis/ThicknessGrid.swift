import Foundation
import simd

/// The model cut into cubes, each one inside it knowing how thick the wall is there.
///
/// Thickness is the diameter of the largest sphere that fits inside the model and
/// holds the point (Hildebrand and Rüegsegger's "local thickness").
nonisolated struct ThicknessGrid: Sendable {
    struct Cell: Sendable, Equatable {
        /// Position in the grid, along x, y and z.
        var index: SIMD3<Int32>
        /// From the cube's center to the closest point of the surface.
        var distance: Float
        /// Across the largest fitting sphere that reaches this cube.
        var thickness: Float = 0
    }

    /// About how many cubes the bounding box is cut into.
    static let targetCount = 10_000

    /// The corner of the first cube. The grid is centered on the model.
    var origin: SIMD3<Float>
    var cellSize: Float
    /// Cubes along x, y and z, inside the model or not.
    var counts: SIMD3<Int32>
    /// Only the cubes whose center is inside the model.
    var cells: [Cell]
    /// The largest of the cells' thicknesses.
    var maximumThickness: Float
    /// The bounding box of the model.
    var minimum: SIMD3<Float>
    var maximum: SIMD3<Float>
    /// The model's triangles, for finding what is under the pointer.
    var surface = TriangleTree([])
    /// Every cube's thickness, x changing fastest; 0 for cubes outside the model.
    private(set) var field: [Float] = []

    func center(of index: SIMD3<Int32>) -> SIMD3<Float> {
        origin + (SIMD3<Float>(index) + 0.5) * cellSize
    }

    /// The most cubes along one side, which is as far as a 3D texture reaches.
    static let maximumSide = 2048

    /// Measures a closed mesh. Throws `CancellationError` if the task is cancelled.
    /// - Parameter progress: told how much of the measuring is done, from 0 to 1. The
    ///   first call, with 0, comes once the model is ready to be measured.
    @concurrent
    static func measure(
        _ mesh: Mesh,
        progress: @Sendable (Double) async -> Void = { _ in }
    ) async throws -> ThicknessGrid {
        let triangles = stride(from: 0, to: mesh.vertices.count - 2, by: 3).map { start in
            Triangle(
                a: mesh.vertices[start].position,
                b: mesh.vertices[start + 1].position,
                c: mesh.vertices[start + 2].position
            )
        }
        let size = simd_max(mesh.size, SIMD3(repeating: 0))
        let (cellSize, counts) = layout(for: size)
        var grid = ThicknessGrid(
            origin: mesh.center - SIMD3<Float>(counts) * cellSize / 2,
            cellSize: cellSize,
            counts: counts,
            cells: [],
            maximumThickness: 0,
            minimum: mesh.minimum,
            maximum: mesh.maximum
        )
        guard !triangles.isEmpty else { return grid }

        let inside = try grid.indicesInside(triangles)
        let tree = TriangleTree(triangles)
        await progress(0)
        grid.surface = tree
        grid.cells = try await grid.cells(at: inside, nearestIn: tree, progress: progress)
        try grid.fitSpheres()
        return grid
    }

    /// How far apart the samples are when looking into a wall from its surface.
    var inwardStep: Float { cellSize / 2 }

    /// How many such samples reach as far as the largest sphere is wide.
    var inwardSteps: Int { Int((maximumThickness / inwardStep).rounded(.up)) }

    /// The thickness shown at a point, matching the colors there. `nil` where no
    /// cube near it is inside.
    ///
    /// Only small spheres reach into a sharp corner, so reading right at a surface
    /// would show every edge as thin. From a surface this instead looks into the
    /// wall until it comes out the other side, and takes the most it passes.
    /// - Parameter inward: from a surface point, into the model; `nil` for a point
    ///   on the face of a cut, which is read where it is.
    func thickness(at point: SIMD3<Float>, inward: SIMD3<Float>? = nil) -> Float? {
        guard let inward else { return blend(at: point).thickness }
        var best: Float?
        for number in 0...inwardSteps {
            let sample = blend(at: point + inward * (Float(number) * inwardStep))
            // The first samples sit on the surface, where little is inside yet.
            if number > 2, sample.inside < 0.5 { break }
            if let thickness = sample.thickness { best = max(best ?? 0, thickness) }
        }
        return best
    }

    /// The cubes around a point blended as the renderer's texture sampler does, and
    /// what share of that blend is inside the model.
    private func blend(at point: SIMD3<Float>) -> (thickness: Float?, inside: Float) {
        guard !field.isEmpty else { return (nil, 0) }
        let position = (point - origin) / cellSize - 0.5
        let base = position.rounded(.down)
        let part = position - base
        var total: Float = 0
        var weight: Float = 0
        for corner in 0..<8 {
            let step = SIMD3<Int32>(Int32(corner & 1), Int32(corner >> 1 & 1), Int32(corner >> 2 & 1))
            let index = simd_clamp(SIMD3<Int32>(base) &+ step, SIMD3(repeating: 0), counts &- 1)
            let value = field[slot(index)]
            if value == 0 { continue }
            var share: Float = 1
            for axis in 0..<3 { share *= step[axis] == 1 ? part[axis] : 1 - part[axis] }
            total += value * share
            weight += share
        }
        return (weight > 0.001 ? total / weight : nil, weight)
    }

    /// Where a cube is in `field`.
    private func slot(_ index: SIMD3<Int32>) -> Int {
        (Int(index.z) * Int(counts.y) + Int(index.y)) * Int(counts.x) + Int(index.x)
    }

    /// Each cube's distance is the radius of a sphere that fits there. Every sphere
    /// gives its diameter to the cubes it reaches, and each cube keeps the largest.
    private mutating func fitSpheres() throws {
        let total = Int(counts.x) * Int(counts.y) * Int(counts.z)
        var distances = [Float](repeating: -1, count: total)
        for cell in cells { distances[slot(cell.index)] = cell.distance }
        func isInGrid(_ index: SIMD3<Int32>) -> Bool {
            index.min() >= 0 && index.x < counts.x && index.y < counts.y && index.z < counts.z
        }
        var around: [(offset: SIMD3<Int32>, length: Float)] = []
        for z in Int32(-1)...1 {
            for y in Int32(-1)...1 {
                for x in Int32(-1)...1 where x != 0 || y != 0 || z != 0 {
                    around.append((SIMD3(x, y, z), simd_length(SIMD3<Float>(Float(x), Float(y), Float(z)))))
                }
            }
        }

        var result = [Float](repeating: 0, count: total)
        // The nearest wall can be half a cube further from a cube's center than the
        // sphere beside it reaches, so spheres are given that much slack.
        let slack = cellSize / 2
        for (number, cell) in cells.enumerated() {
            if number % 256 == 0 { try Task.checkCancellation() }
            // A sphere wholly inside a neighbor's adds nothing. This drops most.
            let isCovered = around.contains { offset, length in
                let other = cell.index &+ offset
                return isInGrid(other)
                    && distances[slot(other)] >= cell.distance + (length - 1e-4) * cellSize
            }
            if isCovered { continue }

            let reach = cell.distance + slack
            let steps = Int32((reach / cellSize).rounded(.down))
            let low = simd_max(cell.index &- steps, SIMD3(repeating: 0))
            let high = simd_min(cell.index &+ steps, counts &- 1)
            let limit = (reach / cellSize) * (reach / cellSize)
            for z in low.z...high.z {
                for y in low.y...high.y {
                    for x in low.x...high.x {
                        let index = SIMD3(x, y, z)
                        let away = SIMD3<Float>(index &- cell.index)
                        let slot = slot(index)
                        if distances[slot] >= 0, simd_length_squared(away) <= limit {
                            result[slot] = max(result[slot], cell.distance * 2)
                        }
                    }
                }
            }
        }

        for number in cells.indices {
            cells[number].thickness = result[slot(cells[number].index)]
        }
        maximumThickness = cells.reduce(0) { max($0, $1.thickness) }
        field = result
    }

    /// The cube size that cuts a box of `size` into about `targetCount` cubes.
    static func layout(for size: SIMD3<Float>) -> (cellSize: Float, counts: SIMD3<Int32>) {
        let largest = max(size.x, size.y, size.z)
        guard largest > 0 else { return (1, SIMD3(repeating: 1)) }
        let volume = Double(size.x) * Double(size.y) * Double(size.z)
        var cellSize = max(Float(cbrt(volume / Double(targetCount))), largest / Float(maximumSide - 1))
        while true {
            // A hair is taken off so rounding does not add a layer of cubes.
            let along = simd_max((size / cellSize - 0.001).rounded(.up), SIMD3(repeating: 1))
            // A very flat box rounds up to far more cubes than its volume suggests.
            if along.x * along.y * along.z <= Float(targetCount) * 1.1 {
                return (cellSize, SIMD3<Int32>(along))
            }
            cellSize *= 1.02
        }
    }

    /// Measures from each cube's center, spread over the processor's cores.
    @concurrent
    private func cells(
        at indices: [SIMD3<Int32>],
        nearestIn tree: TriangleTree,
        progress: @Sendable (Double) async -> Void
    ) async throws -> [Cell] {
        // Many more batches than cores, so progress moves in small steps.
        let size = max(indices.count / 200, 64)
        var starts = stride(from: 0, to: indices.count, by: size).makeIterator()
        return try await withThrowingTaskGroup(of: (Int, [Cell]).self) { group in
            func addNext() {
                guard let start = starts.next() else { return }
                let batch = indices[start..<min(start + size, indices.count)]
                group.addTask {
                    try Task.checkCancellation()
                    let cells = batch.map { index in
                        Cell(index: index, distance: tree.distance(to: center(of: index)))
                    }
                    return (start, cells)
                }
            }
            // Only a batch per core waits at a time. Queuing them all at once keeps
            // this loop from running, and reporting, until every one is done.
            for _ in 0..<max(ProcessInfo.processInfo.activeProcessorCount - 1, 1) { addNext() }

            var batches: [(Int, [Cell])] = []
            var done = 0
            for try await batch in group {
                addNext()
                batches.append(batch)
                done += batch.1.count
                await progress(Double(done) / Double(indices.count))
            }
            return batches.sorted { $0.0 < $1.0 }.flatMap(\.1)
        }
    }

    /// Casts a ray up each column of cubes and counts the surfaces it passes through.
    private func indicesInside(_ triangles: [Triangle]) throws -> [SIMD3<Int32>] {
        let (width, depth) = (Int(counts.x), Int(counts.y))
        // Rays are a little off center, so they do not run along edges or through corners.
        let offset = SIMD2<Double>(0.5 + 1.3e-4, 0.5 + 2.9e-4) * Double(cellSize)
        let corner = SIMD2(Double(origin.x), Double(origin.y)) + offset
        let step = Double(cellSize)
        var crossings = [[(height: Float, direction: Int)]](repeating: [], count: width * depth)

        for (number, triangle) in triangles.enumerated() {
            if number % 1024 == 0 { try Task.checkCancellation() }
            let a = SIMD2(Double(triangle.a.x), Double(triangle.a.y))
            let b = SIMD2(Double(triangle.b.x), Double(triangle.b.y))
            let c = SIMD2(Double(triangle.c.x), Double(triangle.c.y))
            let area = Self.cross(b - a, c - a)
            // Seen edge on: a ray cannot pass through it.
            if area == 0 { continue }
            let low = (simd_min(a, simd_min(b, c)) - corner) / step
            let high = (simd_max(a, simd_max(b, c)) - corner) / step
            let columns = max(0, Int(low.x.rounded(.up)))..<min(width, Int(high.x.rounded(.down)) + 1)
            let rows = max(0, Int(low.y.rounded(.up)))..<min(depth, Int(high.y.rounded(.down)) + 1)
            guard !columns.isEmpty, !rows.isEmpty else { continue }

            for row in rows {
                for column in columns {
                    let point = corner + SIMD2(Double(column), Double(row)) * step
                    let u = Self.cross(b - point, c - point) / area
                    let v = Self.cross(c - point, a - point) / area
                    let w = 1 - u - v
                    guard u >= 0, v >= 0, w >= 0 else { continue }
                    let height =
                        Float(u) * triangle.a.z + Float(v) * triangle.b.z + Float(w) * triangle.c.z
                    crossings[row * width + column].append((height, area > 0 ? 1 : -1))
                }
            }
        }

        var result: [SIMD3<Int32>] = []
        for row in 0..<depth {
            for column in 0..<width {
                let found = crossings[row * width + column]
                guard !found.isEmpty else { continue }
                for layer in 0..<Int(counts.z) {
                    let height = origin.z + (Float(layer) + 0.5) * cellSize
                    // Inside if the surfaces above do not cancel out.
                    let winding = found.reduce(0) { $1.height > height ? $0 + $1.direction : $0 }
                    if winding != 0 {
                        result.append(SIMD3(Int32(column), Int32(row), Int32(layer)))
                    }
                }
            }
        }
        return result
    }

    private static func cross(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
        a.x * b.y - a.y * b.x
    }
}
