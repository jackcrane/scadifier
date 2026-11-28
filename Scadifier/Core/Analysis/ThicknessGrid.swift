import Foundation
import simd

/// The model cut into cubes, each one inside it knowing how far the nearest wall is.
nonisolated struct ThicknessGrid: Sendable {
    struct Cell: Sendable, Equatable {
        /// Position in the grid, along x, y and z.
        var index: SIMD3<Int32>
        /// From the cube's center to the closest point of the surface.
        var distance: Float
    }

    /// About how many cubes the bounding box is cut into.
    static let targetCount = 100_000

    /// The corner of the first cube. The grid is centered on the model.
    var origin: SIMD3<Float>
    var cellSize: Float
    /// Cubes along x, y and z, inside the model or not.
    var counts: SIMD3<Int32>
    /// Only the cubes whose center is inside the model.
    var cells: [Cell]
    /// The largest of the cells' distances.
    var maximumDistance: Float
    /// The bounding box of the model.
    var minimum: SIMD3<Float>
    var maximum: SIMD3<Float>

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
            maximumDistance: 0,
            minimum: mesh.minimum,
            maximum: mesh.maximum
        )
        guard !triangles.isEmpty else { return grid }

        let inside = try grid.indicesInside(triangles)
        let tree = TriangleTree(triangles)
        await progress(0)
        grid.cells = try await grid.cells(at: inside, nearestIn: tree, progress: progress)
        grid.maximumDistance = grid.cells.reduce(0) { max($0, $1.distance) }
        return grid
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
