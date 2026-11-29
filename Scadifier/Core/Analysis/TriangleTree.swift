import simd

/// Where a ray passes through a triangle.
nonisolated struct Crossing: Sendable {
    var distance: Float
    /// +1 where the ray leaves through the triangle's front and -1 where it enters.
    var direction: Int
    /// Out of the triangle's front.
    var normal: SIMD3<Float>
}

nonisolated struct Triangle: Sendable {
    var a, b, c: SIMD3<Float>

    var center: SIMD3<Float> { (a + b + c) / 3 }

    /// Where a ray passes through the triangle, after Möller and Trumbore.
    func crossing(
        from origin: SIMD3<Float>,
        along ray: SIMD3<Float>
    ) -> Crossing? {
        let ab = b - a
        let ac = c - a
        let p = simd_cross(ray, ac)
        let determinant = simd_dot(ab, p)
        // Seen edge on.
        if determinant == 0 { return nil }
        let from = origin - a
        let u = simd_dot(from, p) / determinant
        let q = simd_cross(from, ab)
        let v = simd_dot(ray, q) / determinant
        guard u >= 0, v >= 0, u + v <= 1 else { return nil }
        let distance = simd_dot(ac, q) / determinant
        guard distance > 0 else { return nil }
        return Crossing(
            distance: distance,
            direction: determinant < 0 ? 1 : -1,
            normal: simd_normalize(simd_cross(ab, ac))
        )
    }

    /// Squared distance from `p` to the closest point of the triangle.
    /// From Ericson, Real-Time Collision Detection, section 5.1.5.
    func distanceSquared(to p: SIMD3<Float>) -> Float {
        let ab = b - a
        let ac = c - a
        let ap = p - a
        let d1 = simd_dot(ab, ap)
        let d2 = simd_dot(ac, ap)
        if d1 <= 0, d2 <= 0 { return simd_length_squared(ap) }

        let bp = p - b
        let d3 = simd_dot(ab, bp)
        let d4 = simd_dot(ac, bp)
        if d3 >= 0, d4 <= d3 { return simd_length_squared(bp) }

        let vc = d1 * d4 - d3 * d2
        if vc <= 0, d1 >= 0, d3 <= 0 {
            return simd_length_squared(ap - ab * (d1 / (d1 - d3)))
        }

        let cp = p - c
        let d5 = simd_dot(ab, cp)
        let d6 = simd_dot(ac, cp)
        if d6 >= 0, d5 <= d6 { return simd_length_squared(cp) }

        let vb = d5 * d2 - d1 * d6
        if vb <= 0, d2 >= 0, d6 <= 0 {
            return simd_length_squared(ap - ac * (d2 / (d2 - d6)))
        }

        let va = d3 * d6 - d5 * d4
        if va <= 0, d4 - d3 >= 0, d5 - d6 >= 0 {
            return simd_length_squared(bp - (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6))))
        }

        let total = va + vb + vc
        // A triangle with no area, which the cases above have not caught.
        guard total != 0 else { return simd_length_squared(ap) }
        return simd_length_squared(ap - ab * (vb / total) - ac * (vc / total))
    }
}

/// Boxes within boxes around the triangles, to find the nearest without trying all.
nonisolated struct TriangleTree: Sendable {
    private struct Node {
        var minimum: SIMD3<Float>
        var maximum: SIMD3<Float>
        var range: Range<Int>
        /// The two halves, or `nil` for a leaf.
        var children: (Int, Int)?

        func distanceSquared(to p: SIMD3<Float>) -> Float {
            let outside = simd_max(simd_max(minimum - p, p - maximum), SIMD3(repeating: 0))
            return simd_length_squared(outside)
        }
    }

    private var triangles: [Triangle]
    private var nodes: [Node] = []

    init(_ triangles: [Triangle]) {
        self.triangles = triangles
        if !triangles.isEmpty { _ = build(0..<triangles.count) }
    }

    private mutating func build(_ range: Range<Int>) -> Int {
        var minimum = triangles[range.lowerBound].a
        var maximum = minimum
        for triangle in triangles[range] {
            minimum = simd_min(minimum, simd_min(triangle.a, simd_min(triangle.b, triangle.c)))
            maximum = simd_max(maximum, simd_max(triangle.a, simd_max(triangle.b, triangle.c)))
        }
        let index = nodes.count
        nodes.append(Node(minimum: minimum, maximum: maximum, range: range))
        guard range.count > 8 else { return index }

        // Halved along the longest side, by where the triangles' centers lie.
        let size = maximum - minimum
        let axis = size.x >= size.y && size.x >= size.z ? 0 : size.y >= size.z ? 1 : 2
        let middle = range.lowerBound + range.count / 2
        split(range, at: middle, along: axis)
        let first = build(range.lowerBound..<middle)
        let second = build(middle..<range.upperBound)
        nodes[index].children = (first, second)
        return index
    }

    /// Reorders `range` so that nothing before `middle` lies beyond anything from it
    /// on. Quickselect: much less work than sorting, which the halves do not need.
    private mutating func split(_ range: Range<Int>, at middle: Int, along axis: Int) {
        var low = range.lowerBound
        var high = range.upperBound - 1
        while low < high {
            let pivot = triangles[(low + high) / 2].center[axis]
            var i = low
            var j = high
            while i <= j {
                while triangles[i].center[axis] < pivot { i += 1 }
                while triangles[j].center[axis] > pivot { j -= 1 }
                if i <= j {
                    triangles.swapAt(i, j)
                    i += 1
                    j -= 1
                }
            }
            if middle <= j {
                high = j
            } else if middle >= i {
                low = i
            } else {
                return
            }
        }
    }

    /// Distance from `p` to the closest triangle; `limit` if none is closer than that.
    func distance(to p: SIMD3<Float>, within limit: Float = .infinity) -> Float {
        closest(to: p, within: limit).distance
    }

    /// The closest triangle to `p` as well as how far it is. `normal` is out of its
    /// front; zero if none is closer than `limit`.
    func closest(
        to p: SIMD3<Float>,
        within limit: Float = .infinity
    ) -> (distance: Float, normal: SIMD3<Float>) {
        var best = (squared: limit * limit, triangle: -1)
        if !nodes.isEmpty { search(0, p, &best) }
        guard best.triangle >= 0 else { return (best.squared.squareRoot(), .zero) }
        let triangle = triangles[best.triangle]
        let normal = simd_cross(triangle.b - triangle.a, triangle.c - triangle.a)
        let length = simd_length(normal)
        return (best.squared.squareRoot(), length > 0 ? normal / length : .zero)
    }

    /// Every triangle the ray passes through, nearest first.
    func crossings(from origin: SIMD3<Float>, along ray: SIMD3<Float>) -> [Crossing] {
        var found: [Crossing] = []
        var waiting = nodes.isEmpty ? [] : [0]
        let inverse = 1 / ray
        while let index = waiting.popLast() {
            let node = nodes[index]
            let first = (node.minimum - origin) * inverse
            let second = (node.maximum - origin) * inverse
            let enter = simd_reduce_max(simd_min(first, second))
            let leave = simd_reduce_min(simd_max(first, second))
            if leave < max(enter, 0) { continue }
            if let (left, right) = node.children {
                waiting += [left, right]
                continue
            }
            for triangle in triangles[node.range] {
                if let hit = triangle.crossing(from: origin, along: ray) { found.append(hit) }
            }
        }
        return found.sorted { $0.distance < $1.distance }
    }

    /// The first triangle the ray passes through, if there is one within `limit`.
    func nearestCrossing(
        from origin: SIMD3<Float>,
        along ray: SIMD3<Float>,
        within limit: Float
    ) -> Crossing? {
        var nearest: Crossing?
        var reach = limit
        var waiting = nodes.isEmpty ? [] : [0]
        let inverse = 1 / ray
        while let index = waiting.popLast() {
            let node = nodes[index]
            let first = (node.minimum - origin) * inverse
            let second = (node.maximum - origin) * inverse
            let enter = simd_reduce_max(simd_min(first, second))
            let leave = simd_reduce_min(simd_max(first, second))
            if leave < max(enter, 0) || enter > reach { continue }
            if let (left, right) = node.children {
                waiting += [left, right]
                continue
            }
            for triangle in triangles[node.range] {
                if let hit = triangle.crossing(from: origin, along: ray), hit.distance <= reach {
                    nearest = hit
                    reach = hit.distance
                }
            }
        }
        return nearest
    }

    private func search(_ index: Int, _ p: SIMD3<Float>, _ best: inout (squared: Float, triangle: Int)) {
        let node = nodes[index]
        guard let (first, second) = node.children else {
            for number in node.range {
                let squared = triangles[number].distanceSquared(to: p)
                if squared < best.squared { best = (squared, number) }
            }
            return
        }
        // The nearer box first, so the farther one can often be skipped.
        var near = (first, nodes[first].distanceSquared(to: p))
        var far = (second, nodes[second].distanceSquared(to: p))
        if far.1 < near.1 { swap(&near, &far) }
        if near.1 < best.squared { search(near.0, p, &best) }
        if far.1 < best.squared { search(far.0, p, &best) }
    }
}
