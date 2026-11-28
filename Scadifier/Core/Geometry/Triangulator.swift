import simd

/// Splits a flat polygon into triangles, concave ones included, by ear clipping.
nonisolated enum Triangulator {
    static func triangles(of corners: [SIMD3<Float>]) -> [(Int, Int, Int)] {
        guard corners.count >= 3 else { return [] }
        if corners.count == 3 { return [(0, 1, 2)] }

        // Newell's method: a normal that holds for concave outlines too.
        var normal = SIMD3<Float>(repeating: 0)
        for index in corners.indices {
            let a = corners[index]
            let b = corners[(index + 1) % corners.count]
            normal += SIMD3(
                (a.y - b.y) * (a.z + b.z),
                (a.z - b.z) * (a.x + b.x),
                (a.x - b.x) * (a.y + b.y)
            )
        }

        /// Positive when `b` turns left, seen against the polygon's normal.
        func turn(_ a: Int, _ b: Int, _ c: Int) -> Float {
            simd_dot(simd_cross(corners[b] - corners[a], corners[c] - corners[b]), normal)
        }
        func contains(_ triangle: (Int, Int, Int), _ point: Int) -> Bool {
            let p = corners[point]
            func side(_ a: Int, _ b: Int) -> Float {
                simd_dot(simd_cross(corners[b] - corners[a], p - corners[a]), normal)
            }
            return side(triangle.0, triangle.1) >= 0 && side(triangle.1, triangle.2) >= 0
                && side(triangle.2, triangle.0) >= 0
        }

        var remaining = Array(corners.indices)
        var result: [(Int, Int, Int)] = []
        while remaining.count > 3 {
            let count = remaining.count
            let ear = (0..<count).first { position in
                let triangle = (
                    remaining[(position + count - 1) % count], remaining[position],
                    remaining[(position + 1) % count]
                )
                guard turn(triangle.0, triangle.1, triangle.2) > 0 else { return false }
                return !remaining.contains { other in
                    other != triangle.0 && other != triangle.1 && other != triangle.2
                        && contains(triangle, other)
                }
            }
            // Degenerate outlines may have no ear; clip anyway so this always ends.
            let position = ear ?? 0
            result.append(
                (
                    remaining[(position + count - 1) % count], remaining[position],
                    remaining[(position + 1) % count]
                )
            )
            remaining.remove(at: position)
        }
        result.append((remaining[0], remaining[1], remaining[2]))
        return result
    }
}
