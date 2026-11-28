import simd

/// The edges of a mesh worth drawing as lines: not the diagonals that splitting a
/// flat face into triangles leaves behind.
nonisolated enum MeshEdges {
    struct Edge: Sendable, Equatable {
        var ax, ay, az: Float
        var bx, by, bz: Float
        /// Normals of the faces on either side.
        var mx, my, mz: Float
        var nx, ny, nz: Float
        /// 1 if always an edge. 0 if only where it outlines the shape, which depends
        /// on where it is seen from, as along the side of a cylinder.
        var isSharp: UInt32
        /// The face's color, as in `Mesh.Vertex`. Where two colors meet, one of them.
        var color: UInt32
    }

    /// Faces turning by more than this many degrees meet in a sharp edge.
    static let creaseAngle: Float = 25

    /// - Parameter vertices: three to a triangle.
    static func edges(of vertices: [Mesh.Vertex]) -> [Edge] {
        struct Side {
            var a, b: SIMD3<Float>
            var first: SIMD3<Float>
            var second: SIMD3<Float>?
            var color: UInt32
            /// Between two colors, or shared by more than two faces.
            var isForced = false
        }

        // Triangles do not share vertices, so equal positions are matched up here.
        var points: [SIMD3<Float>: UInt32] = [:]
        points.reserveCapacity(vertices.count / 6)
        var found: [UInt64: Int] = [:]
        found.reserveCapacity(vertices.count / 2)
        var sides: [Side] = []
        sides.reserveCapacity(vertices.count / 2)

        for start in stride(from: 0, to: vertices.count - 2, by: 3) {
            let corners = (vertices[start], vertices[start + 1], vertices[start + 2])
            let positions = [corners.0.position, corners.1.position, corners.2.position]
            let ids = positions.map { position in
                if let id = points[position] { return id }
                let id = UInt32(points.count)
                points[position] = id
                return id
            }
            let normal = corners.0.normal
            let color = corners.0.color
            for (i, j) in [(0, 1), (1, 2), (2, 0)] {
                let key = UInt64(min(ids[i], ids[j])) << 32 | UInt64(max(ids[i], ids[j]))
                guard let index = found[key] else {
                    found[key] = sides.count
                    sides.append(Side(a: positions[i], b: positions[j], first: normal, color: color))
                    continue
                }
                if sides[index].second == nil {
                    sides[index].second = normal
                    if sides[index].color != color { sides[index].isForced = true }
                } else {
                    sides[index].isForced = true
                }
            }
        }

        let sharp = cos(creaseAngle * .pi / 180)
        return sides.compactMap { side in
            let (m, n) = (side.first, side.second ?? side.first)
            let turn = simd_dot(m, n)
            let isSharp = side.isForced || side.second == nil || turn < sharp
            // Flat across: never visible as an edge.
            if !isSharp, turn > 0.99999 { return nil }
            return Edge(
                ax: side.a.x,
                ay: side.a.y,
                az: side.a.z,
                bx: side.b.x,
                by: side.b.y,
                bz: side.b.z,
                mx: m.x,
                my: m.y,
                mz: m.z,
                nx: n.x,
                ny: n.y,
                nz: n.z,
                isSharp: isSharp ? 1 : 0,
                color: side.color
            )
        }
    }
}
