import simd

/// Walls too thin for the cubes to resolve are measured from the surface instead:
/// a ray goes straight into the wall, and how far it gets is the thickness.
nonisolated extension ThicknessGrid {
    /// About the most triangles the surface is cut into for measuring.
    static let maximumPieces = 200_000

    /// The surface cut into triangles no wider than a cube where that is affordable,
    /// so that each can show what a ray finds there. Colors are per corner.
    ///
    /// An edge is split by its length alone, so triangles sharing one split it the
    /// same way and no gap opens between them.
    static func pieces(of vertices: [Mesh.Vertex], width: Float) -> [Mesh.Vertex] {
        var area: Float = 0
        for start in stride(from: 0, to: vertices.count - 2, by: 3) {
            let a = vertices[start].position
            area +=
                simd_length(
                    simd_cross(vertices[start + 1].position - a, vertices[start + 2].position - a)
                ) / 2
        }
        let width = max(width, (4 * area / Float(maximumPieces)).squareRoot())

        var result: [Mesh.Vertex] = []
        func middle(_ a: Mesh.Vertex, _ b: Mesh.Vertex) -> Mesh.Vertex {
            var vertex = a
            let position = (a.position + b.position) / 2
            (vertex.x, vertex.y, vertex.z) = (position.x, position.y, position.z)
            return vertex
        }
        func add(_ a: Mesh.Vertex, _ b: Mesh.Vertex, _ c: Mesh.Vertex) {
            let ab = simd_distance_squared(a.position, b.position)
            let bc = simd_distance_squared(b.position, c.position)
            let ca = simd_distance_squared(c.position, a.position)
            let longest = max(ab, bc, ca)
            guard longest > width * width else {
                result += [a, b, c]
                return
            }
            // Halve the longest side, keeping the way round.
            if longest == ab {
                let m = middle(a, b)
                add(a, m, c)
                add(m, b, c)
            } else if longest == bc {
                let m = middle(b, c)
                add(b, m, a)
                add(m, c, a)
            } else {
                let m = middle(c, a)
                add(c, m, b)
                add(m, a, b)
            }
        }
        for start in stride(from: 0, to: vertices.count - 2, by: 3) {
            add(vertices[start], vertices[start + 1], vertices[start + 2])
        }
        return result
    }

    /// How thick the wall under a surface point is, if no more than `thinLimit`.
    /// - Parameter inward: of length 1, from the surface into the model.
    func thinThickness(at point: SIMD3<Float>, inward: SIMD3<Float>) -> Float? {
        // Starting a little inside, so the ray does not meet where it began.
        let start = cellSize * 1e-3
        guard
            let hit = surface.nearestCrossing(
                from: point + inward * start,
                along: inward,
                within: thinLimit - start
            ),
            // Coming out of the model, not into another part of it.
            hit.direction > 0
        else { return nil }
        return hit.distance + start
    }

    /// Where on a piece of the surface its corner is measured: a little toward the
    /// middle, since a ray from a sharp edge itself can run along the next face.
    static func samplePoint(of pieces: [Mesh.Vertex], corner: Int) -> SIMD3<Float> {
        let first = corner - corner % 3
        let middle =
            (pieces[first].position + pieces[first + 1].position + pieces[first + 2].position) / 3
        return simd_mix(pieces[corner].position, middle, SIMD3(repeating: 0.05))
    }

    /// The cubes that rays through thin walls passed, with the thinnest each saw.
    /// Slow to find, and the same for every result on one grid.
    func thinCubes() throws -> [(slot: Int, thickness: Float)] {
        let total = Int(counts.x) * Int(counts.y) * Int(counts.z)
        var thinnest = [Float](repeating: .infinity, count: total)
        for (corner, thickness) in thin.enumerated() where thickness < thinLimit {
            if corner % 1024 == 0 { try Task.checkCancellation() }
            let point = Self.samplePoint(of: pieces, corner: corner)
            let inward = -pieces[corner].normal
            let steps = max(Int((thickness / (cellSize / 2)).rounded(.up)), 1)
            for number in 0...steps {
                let along = point + inward * (thickness * Float(number) / Float(steps))
                let index = SIMD3<Int32>(((along - origin) / cellSize).rounded(.down))
                let slot = slot(simd_clamp(index, SIMD3(repeating: 0), counts &- 1))
                thinnest[slot] = min(thinnest[slot], thickness)
            }
        }
        return thinnest.enumerated().compactMap { slot, thickness in
            thickness < .infinity ? (slot, thickness) : nil
        }
    }

    /// Writes what the rays found into those cubes, so that cut faces through thin
    /// walls have something to show.
    mutating func add(thinCubes: [(slot: Int, thickness: Float)]) {
        for (slot, thickness) in thinCubes where thickness < thinLimit {
            // A cube that reads thick has a big sphere in it, and keeps that.
            if field[slot] < thinLimit { field[slot] = thickness }
        }
    }
}
