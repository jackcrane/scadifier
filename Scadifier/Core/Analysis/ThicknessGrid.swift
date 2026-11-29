import Foundation
import simd

/// The model cut into cubes, each one inside it knowing how thick the wall is there.
///
/// Thickness is the diameter of the largest sphere that fits inside the model and
/// holds the point (Hildebrand and Rüegsegger's "local thickness"). Walls too thin
/// for that to resolve are measured by ray instead.
nonisolated struct ThicknessGrid: Sendable {
    struct Cell: Sendable, Equatable {
        /// Position in the grid, along x, y and z.
        var index: SIMD3<Int32>
        /// From the cube's center to the closest point of the surface.
        var distance: Float
        /// Into the model from the closest wall: the way across it.
        var inward = SIMD3<Float>()
        /// Across the largest fitting sphere that reaches this cube.
        var thickness: Float = 0
    }

    /// About how many cubes the bounding box is cut into at each step of refining,
    /// coarse enough at first to show something at once.
    static let levels = [1_000, 10_000, 100_000, 1_000_000]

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
    /// Every cube's thickness, x changing fastest; 0 for cubes with none.
    var field: [Float] = []
    /// For every cube in or beside the model, the way across its closest wall, in
    /// `field`'s order, as signed bytes the renderer's texture takes.
    var across: [SIMD4<Int8>] = []
    /// The surface in small triangles, three vertices to each, for coloring.
    var pieces: [Mesh.Vertex] = []
    /// What a ray found from each of `pieces`' vertices; no less than `thinLimit`
    /// where the wall is thicker than that.
    var thin: [Float] = []
    /// How finely `pieces` was cut, as a number of cubes.
    var piecesPoints = 0
    /// Walls up to this thick are shown as a ray measures them.
    var thinLimit: Float = 0
    /// `field` as the renderer's texture takes it, worked out off the main thread.
    var texels: [SIMD2<UInt16>] = []

    /// How far this grid reads from a coarser one of the same model, on average over
    /// the coarser one's cubes: as a thickness, and as a share of this one's reading.
    func averageDifference(from coarse: ThicknessGrid) -> (thickness: Float, share: Float) {
        var total: Float = 0
        var shares: Float = 0
        var count: Float = 0
        for cell in coarse.cells {
            let point = coarse.center(of: cell.index)
            guard let fine = thickness(at: point), let rough = coarse.thickness(at: point) else {
                continue
            }
            total += abs(fine - rough)
            shares += abs(fine - rough) / fine
            count += 1
        }
        return count > 0 ? (total / count, shares / count) : (0, 0)
    }

    func center(of index: SIMD3<Int32>) -> SIMD3<Float> {
        origin + (SIMD3<Float>(index) + 0.5) * cellSize
    }

    /// The most cubes along one side, which is as far as a 3D texture reaches.
    static let maximumSide = 2048

    /// Measures a closed mesh. Throws `CancellationError` if the task is cancelled.
    /// - Parameters:
    ///   - points: about how many cubes to cut the bounding box into.
    ///   - detail: cut the surface as finely as for this many cubes, if more, so
    ///     that finer grids can share it.
    ///   - previous: a coarser grid of the same mesh, to build on.
    ///   - interval: how often at most to hand `partial` a result.
    ///   - progress: told how much of the measuring is done, from 0 to 1. The first
    ///     call, with 0, comes once the model is ready to be measured.
    ///   - cubes: told how many of this grid's cubes inside the model are measured.
    ///   - partial: given results on the way from `previous` to the finished grid,
    ///     each a small step on from the last.
    @concurrent
    static func measure(
        _ mesh: Mesh,
        points: Int = 10_000,
        detail: Int? = nil,
        after previous: ThicknessGrid? = nil,
        interval: Duration = .milliseconds(500),
        progress: @Sendable (Double) async -> Void = { _ in },
        cubes: @Sendable (_ done: Int, _ total: Int) async -> Void = { _, _ in },
        partial: (@Sendable (ThicknessGrid) async -> Void)? = nil
    ) async throws -> ThicknessGrid {
        let triangles = stride(from: 0, to: mesh.vertices.count - 2, by: 3).map { start in
            Triangle(
                a: mesh.vertices[start].position,
                b: mesh.vertices[start + 1].position,
                c: mesh.vertices[start + 2].position
            )
        }
        let size = simd_max(mesh.size, SIMD3(repeating: 0))
        let (cellSize, counts) = layout(for: size, count: points)
        var grid = ThicknessGrid(
            origin: mesh.center - SIMD3<Float>(counts) * cellSize / 2,
            cellSize: cellSize,
            counts: counts,
            cells: [],
            maximumThickness: 0,
            minimum: mesh.minimum,
            maximum: mesh.maximum
        )
        // Set by how finely the surface is cut, not by this grid, so that grids sharing
        // a surface agree on which walls are the rays' and none changes hands between.
        let piecesPoints = max(points, detail ?? points)
        let pieceWidth = layout(for: size, count: piecesPoints).cellSize
        grid.thinLimit = pieceWidth * 3
        guard !triangles.isEmpty else { return grid }

        let inside = try grid.indicesInside(triangles)
        grid.surface = previous?.surface ?? TriangleTree(triangles)
        grid.piecesPoints = piecesPoints
        let isSurfaceShared = previous?.piecesPoints == grid.piecesPoints
        if let previous, isSurfaceShared {
            (grid.pieces, grid.thin) = (previous.pieces, previous.thin)
        } else {
            grid.pieces = pieces(of: mesh.vertices, width: pieceWidth)
        }
        await progress(0)

        // Rays first: the results along the way need them.
        let rays = isSurfaceShared ? 0 : grid.pieces.count
        let total = Double(inside.count + rays)
        let measured = grid
        if rays > 0 {
            grid.thin = try await inBatches(rays) { range in
                range.map { corner in
                    let point = samplePoint(of: measured.pieces, corner: corner)
                    let normal = measured.pieces[corner].normal
                    return measured.thinThickness(at: point, inward: -normal) ?? measured.thinLimit
                }
            } finished: { done, _ in
                await progress(Double(done) / total)
            }
        }

        // What the coarser grid said about each of this one's cubes.
        var before: [(thickness: Float, inward: SIMD3<Float>)] = []
        if let previous, partial != nil, !previous.field.isEmpty {
            before = try await inBatches(inside.count) { range in
                range.map { number in
                    let center = measured.center(of: inside[number])
                    return (previous.blend(at: center).thickness ?? 0, previous.inward(at: center))
                }
            }
        }

        // Runs of neighbors, taken from all over the model in turn, so that partial
        // results cover the whole of it.
        let runLength = 64
        let runs = (inside.count + runLength - 1) / runLength
        let stride = coprime(near: Int(Double(runs) * 0.618), to: runs)
        var gathered: [Cell] = []
        gathered.reserveCapacity(inside.count)
        let clock = ContinuousClock()
        var last = clock.now
        var wait = interval
        let passing = before.isEmpty ? [] : try grid.thinCubes()
        let ready = grid
        _ = try await inBatches(runs, atLeast: 1) { range in
            range.map { number in
                let start = number * stride % runs * runLength
                return measured.cells(at: inside[start..<min(start + runLength, inside.count)])
            }
        } finished: { _, batch in
            for run in batch { gathered += run }
            let done = gathered.count
            await cubes(done, inside.count)
            await progress(Double(rays + done) / total)
            guard let partial, !before.isEmpty, done < inside.count,
                clock.now - last >= wait
            else { return }
            let began = clock.now
            var step = ready
            step.cells = gathered
            let share = Float(done) / Float(inside.count)
            guard (try? step.fitSpheres()) != nil else { return }
            step.move(from: before, at: inside, share: share)
            step.finish(thinCubes: passing)
            await partial(step)
            last = clock.now
            // Results that are slow to put together come less often.
            if interval > .zero { wait = max(interval, (last - began) * 2) }
        }
        grid.cells = gathered
        try grid.fitSpheres()
        grid.spreadAcross()
        grid.finish(thinCubes: try grid.thinCubes())
        return grid
    }

    /// Goes only `share` of the way from what a coarser grid said to what has been
    /// measured so far, so the picture changes bit by bit.
    private mutating func move(
        from before: [(thickness: Float, inward: SIMD3<Float>)],
        at inside: [SIMD3<Int32>],
        share: Float
    ) {
        var moved = [Float](repeating: 0, count: field.count)
        for (number, index) in inside.enumerated() {
            let slot = slot(index)
            let (old, new) = (before[number].thickness, field[slot])
            moved[slot] = new == 0 ? old : old == 0 ? new : old + (new - old) * share
            // Cubes not measured yet keep what the coarser grid said.
            if across[slot] == .zero { across[slot] = Self.packed(before[number].inward) }
        }
        field = moved
        spreadAcross()
    }

    /// Adds the thin walls and gets the result ready to draw.
    private mutating func finish(thinCubes: [(slot: Int, thickness: Float)]) {
        add(thinCubes: thinCubes)
        maximumThickness = field.max() ?? 0
        texels = ThicknessColors.texels(of: self)
    }

    /// A step that visits every one of `count` places before any twice.
    private static func coprime(near start: Int, to count: Int) -> Int {
        var step = max(start, 1)
        func divisor(_ a: Int, _ b: Int) -> Int { b == 0 ? a : divisor(b, a % b) }
        while divisor(step, max(count, 1)) != 1 { step += 1 }
        return step
    }

    /// The cubes at `indices`, each measured to the closest point of the surface.
    private func cells(at indices: ArraySlice<SIMD3<Int32>>) -> [Cell] {
        var result: [Cell] = []
        result.reserveCapacity(indices.count)
        for index in indices {
            // The wall is no further than the last cube's was plus the way from there,
            // and knowing that lets most of the surface be skipped.
            var limit = Float.infinity
            if let last = result.last {
                let apart = simd_length(SIMD3<Float>(index &- last.index)) * cellSize
                limit = (last.distance + apart) * 1.001 + cellSize * 1e-3
            }
            let wall = surface.closest(to: center(of: index), within: limit)
            result.append(Cell(index: index, distance: wall.distance, inward: -wall.normal))
        }
        return result
    }

    /// How far apart the samples are when looking into a wall from its surface. Fine
    /// grids take longer strides, so that drawing stays quick.
    var inwardStep: Float { max(cellSize / 2, maximumThickness / 96) }

    /// How many such samples reach as far as the largest sphere is wide.
    var inwardSteps: Int { Int((maximumThickness / inwardStep).rounded(.up)) }

    /// The thickness shown at a point, matching the colors there. `nil` where
    /// nothing near it was measured.
    ///
    /// Only small spheres reach into a sharp corner, so reading right at one point
    /// would show every edge as thin. Instead this looks along a line until out of
    /// the model, and takes the most it passes.
    ///
    /// From a surface the line goes straight in. On a cut face it goes straight
    /// through the face, as it would were that face a surface, so the two look
    /// alike. A line running along a wall would read whatever is at its end, so a
    /// cut face also looks across its closest wall and keeps the lesser.
    /// - Parameters:
    ///   - inward: from a surface point, into the model; `nil` for a point on the
    ///     face of a cut.
    ///   - cut: which way the face of the cut looks.
    func thickness(
        at point: SIMD3<Float>,
        inward: SIMD3<Float>? = nil,
        cut: SIMD3<Float>? = nil
    ) -> Float? {
        if let inward {
            return thinThickness(at: point, inward: inward) ?? most(from: point, along: inward)
        }
        let here = blend(at: point).thickness
        func through(_ direction: SIMD3<Float>) -> Float? {
            guard simd_length(direction) > 0.5 else { return nil }
            return [here, most(from: point, along: direction), most(from: point, along: -direction)]
                .compactMap { $0 }
                .max()
        }
        let readings = [cut.flatMap(through), through(self.inward(at: point))].compactMap { $0 }
        return readings.min() ?? here
    }

    /// The most read going from `point` until out of the model.
    private func most(from point: SIMD3<Float>, along direction: SIMD3<Float>) -> Float? {
        var best: Float?
        for number in 0...inwardSteps {
            let sample = blend(at: point + direction * (Float(number) * inwardStep))
            // The first samples may sit on the surface, where little is inside yet.
            if number > 2, sample.inside < 0.5 { break }
            if let thickness = sample.thickness { best = max(best ?? 0, thickness) }
        }
        return best
    }

    /// The way across the wall closest to the cube holding `point`.
    private func inward(at point: SIMD3<Float>) -> SIMD3<Float> {
        guard !across.isEmpty else { return .zero }
        let index = SIMD3<Int32>(((point - origin) / cellSize).rounded(.down))
        let found = across[slot(simd_clamp(index, SIMD3(repeating: 0), counts &- 1))]
        return SIMD3(Float(found.x), Float(found.y), Float(found.z)) / 127
    }

    private static func packed(_ direction: SIMD3<Float>) -> SIMD4<Int8> {
        let scaled = (direction * 127).rounded(.toNearestOrAwayFromZero)
        return SIMD4(Int8(scaled.x), Int8(scaled.y), Int8(scaled.z), 0)
    }

    /// Gives cubes just outside the model their neighbor's direction, since a point
    /// of the model near its surface can lie in one of them.
    private mutating func spreadAcross() {
        let measured = across
        for slot in measured.indices where measured[slot] != .zero {
            let index = SIMD3<Int32>(
                Int32(slot % Int(counts.x)),
                Int32(slot / Int(counts.x) % Int(counts.y)),
                Int32(slot / Int(counts.x) / Int(counts.y))
            )
            for axis in 0..<3 {
                for side in [-1, 1] as [Int32] {
                    var other = index
                    other[axis] += side
                    guard other[axis] >= 0, other[axis] < counts[axis] else { continue }
                    let next = self.slot(other)
                    if measured[next] == .zero { across[next] = measured[slot] }
                }
            }
        }
    }

    /// The eight cubes around a point and how much each counts in a blend there, as
    /// the renderer's texture sampler has it.
    private func forEachNeighbor(of point: SIMD3<Float>, _ body: (Int, Float) -> Void) {
        let position = (point - origin) / cellSize - 0.5
        let base = position.rounded(.down)
        let part = position - base
        for corner in 0..<8 {
            let step = SIMD3<Int32>(Int32(corner & 1), Int32(corner >> 1 & 1), Int32(corner >> 2 & 1))
            let index = simd_clamp(SIMD3<Int32>(base) &+ step, SIMD3(repeating: 0), counts &- 1)
            var share: Float = 1
            for axis in 0..<3 { share *= step[axis] == 1 ? part[axis] : 1 - part[axis] }
            body(slot(index), share)
        }
    }

    /// The cubes around a point blended as the renderer's texture sampler does, and
    /// what share of that blend is inside the model.
    fileprivate func blend(at point: SIMD3<Float>) -> (thickness: Float?, inside: Float) {
        guard !field.isEmpty else { return (nil, 0) }
        var total: Float = 0
        var weight: Float = 0
        forEachNeighbor(of: point) { slot, share in
            if field[slot] == 0 { return }
            total += field[slot] * share
            weight += share
        }
        return (weight > 0.001 ? total / weight : nil, weight)
    }

    /// Where a cube is in `field`.
    func slot(_ index: SIMD3<Int32>) -> Int {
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

        var spheres: [Cell] = []
        for (number, cell) in cells.enumerated() {
            if number % 4096 == 0 { try Task.checkCancellation() }
            // A sphere wholly inside a neighbor's adds nothing. This drops most.
            let isCovered = around.contains { offset, length in
                let other = cell.index &+ offset
                return isInGrid(other)
                    && distances[slot(other)] >= cell.distance + (length - 1e-4) * cellSize
            }
            if !isCovered { spheres.append(cell) }
        }
        // Largest first, so a cube keeps the first it is given and can be skipped
        // from then on. Writing every sphere out in full would take far too long.
        spheres.sort { $0.distance > $1.distance }

        // For each row along x, where to find the next cube still waiting: itself, or
        // further along. One extra place ends each row.
        let width = Int(counts.x)
        var next: [Int32] = []
        next.reserveCapacity(total + total / max(width, 1))
        for row in 0..<total / width {
            for x in 0...width {
                let isWaiting = x == width || distances[row * width + x] >= 0
                next.append(Int32(isWaiting ? x : x + 1))
            }
        }
        func waiting(from x: Int, row start: Int) -> Int {
            var x = x
            while Int(next[start + x]) != x {
                // Shortens the way for next time.
                let further = Int(next[start + x])
                next[start + x] = next[start + further]
                x = Int(next[start + x])
            }
            return x
        }

        var result = [Float](repeating: 0, count: total)
        // The nearest wall can be half a cube further from a cube's center than the
        // sphere beside it reaches, so spheres are given that much slack.
        let slack = cellSize / 2
        for (number, sphere) in spheres.enumerated() {
            if number % 256 == 0 { try Task.checkCancellation() }
            let radius = (sphere.distance + slack) / cellSize
            let steps = Int32(radius.rounded(.down))
            let (x, y, z) = (Int(sphere.index.x), sphere.index.y, sphere.index.z)
            for layer in max(z - steps, 0)...min(z + steps, counts.z - 1) {
                for row in max(y - steps, 0)...min(y + steps, counts.y - 1) {
                    let (dy, dz) = (Float(row - y), Float(layer - z))
                    let left = radius * radius - dy * dy - dz * dz
                    if left < 0 { continue }
                    let half = Int(left.squareRoot())
                    let number = Int(layer) * Int(counts.y) + Int(row)
                    let start = number * (width + 1)
                    var column = waiting(from: max(x - half, 0), row: start)
                    while column <= min(x + half, width - 1) {
                        result[number * width + column] = sphere.distance * 2
                        next[start + column] = Int32(column + 1)
                        column = waiting(from: column + 1, row: start)
                    }
                }
            }
        }

        for number in cells.indices {
            cells[number].thickness = result[slot(cells[number].index)]
        }
        field = result
        across = [SIMD4<Int8>](repeating: .zero, count: total)
        for cell in cells { across[slot(cell.index)] = Self.packed(cell.inward) }
    }

    /// The cube size that cuts a box of `size` into about `count` cubes.
    static func layout(
        for size: SIMD3<Float>,
        count: Int
    ) -> (cellSize: Float, counts: SIMD3<Int32>) {
        let largest = max(size.x, size.y, size.z)
        guard largest > 0 else { return (1, SIMD3(repeating: 1)) }
        let volume = Double(size.x) * Double(size.y) * Double(size.z)
        var cellSize = max(Float(cbrt(volume / Double(count))), largest / Float(maximumSide - 1))
        while true {
            // A hair is taken off so rounding does not add a layer of cubes.
            let along = simd_max((size / cellSize - 0.001).rounded(.up), SIMD3(repeating: 1))
            // A very flat box rounds up to far more cubes than its volume suggests.
            if along.x * along.y * along.z <= Float(count) * 1.1 {
                return (cellSize, SIMD3<Int32>(along))
            }
            cellSize *= 1.02
        }
    }

    /// Works out `count` results, spread over the processor's cores.
    /// - Parameters:
    ///   - atLeast: the fewest to hand to a core at a time.
    ///   - finished: told how many are done so far, and the ones just done.
    @concurrent
    private static func inBatches<Result: Sendable>(
        _ count: Int,
        atLeast: Int = 64,
        _ results: @escaping @Sendable (Range<Int>) -> [Result],
        finished: (Int, [Result]) async -> Void = { _, _ in }
    ) async throws -> [Result] {
        // Many more batches than cores, so progress moves in small steps.
        let size = max(count / 200, atLeast)
        var starts = stride(from: 0, to: count, by: size).makeIterator()
        return try await withThrowingTaskGroup(of: (Int, [Result]).self) { group in
            func addNext() {
                guard let start = starts.next() else { return }
                group.addTask {
                    try Task.checkCancellation()
                    return (start, results(start..<min(start + size, count)))
                }
            }
            // Only a batch per core waits at a time. Queuing them all at once keeps
            // this loop from running, and reporting, until every one is done.
            for _ in 0..<max(ProcessInfo.processInfo.activeProcessorCount - 1, 1) { addNext() }

            var batches: [(Int, [Result])] = []
            var done = 0
            for try await batch in group {
                addNext()
                batches.append(batch)
                done += batch.1.count
                await finished(done, batch.1)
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
