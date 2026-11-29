import Foundation
import simd

/// Measures a rendered mesh, so dimensions do not rest on reading pixels.
nonisolated struct GeometryAnalyzer: Sendable {
    private let triangles: [Triangle]
    private let tree: TriangleTree

    let minimum: SIMD3<Float>
    let maximum: SIMD3<Float>
    let volume: Double
    let surfaceArea: Double
    let isManifold: Bool
    let shellCount: Int

    var size: SIMD3<Float> { maximum - minimum }
    var triangleCount: Int { triangles.count }

    init(_ mesh: Mesh) {
        let vertices = mesh.vertices
        var triangles: [Triangle] = []
        triangles.reserveCapacity(vertices.count / 3)
        for index in stride(from: 0, to: vertices.count - 2, by: 3) {
            triangles.append(
                Triangle(
                    a: vertices[index].position,
                    b: vertices[index + 1].position,
                    c: vertices[index + 2].position
                )
            )
        }
        self.triangles = triangles
        tree = TriangleTree(triangles)

        var low = triangles.first?.a ?? .zero
        var high = low
        var volume = 0.0
        var area = 0.0
        // Corners at the same place are one point.
        var points: [SIMD3<Int64>: Int] = [:]
        var corners: [Int] = []
        corners.reserveCapacity(triangles.count * 3)
        for triangle in triangles {
            let (a, b, c) = (SIMD3<Double>(triangle.a), SIMD3<Double>(triangle.b), SIMD3<Double>(triangle.c))
            volume += simd_dot(a, simd_cross(b, c)) / 6
            area += simd_length(simd_cross(b - a, c - a)) / 2
            for point in [triangle.a, triangle.b, triangle.c] {
                low = simd_min(low, point)
                high = simd_max(high, point)
                let scaled = (SIMD3<Double>(point) * 100_000).rounded(.toNearestOrAwayFromZero)
                let key = SIMD3<Int64>(Int64(scaled.x), Int64(scaled.y), Int64(scaled.z))
                let id = points[key] ?? points.count
                points[key] = id
                corners.append(id)
            }
        }
        minimum = low
        maximum = high
        self.volume = volume
        surfaceArea = area

        // Closed and consistently wound: each edge is walked once each way.
        var edges: [SIMD2<Int>: Int] = [:]
        var parent = Array(0..<points.count)
        func root(_ point: Int) -> Int {
            var point = point
            while parent[point] != point {
                parent[point] = parent[parent[point]]
                point = parent[point]
            }
            return point
        }
        for index in stride(from: 0, to: corners.count, by: 3) {
            for side in 0..<3 {
                let (from, to) = (corners[index + side], corners[index + (side + 1) % 3])
                edges[SIMD2(from, to), default: 0] += 1
                parent[root(from)] = root(to)
            }
        }
        isManifold =
            !triangles.isEmpty && edges.allSatisfy { $0.value == 1 && edges[SIMD2($0.key.y, $0.key.x)] == 1 }
        shellCount = Set((0..<points.count).map(root)).count
    }

    /// Distances along the ray to every surface it passes through, nearest first.
    func hits(from origin: SIMD3<Float>, direction: SIMD3<Float>) -> [Float] {
        guard simd_length(direction) > 0 else { return [] }
        var result: [(Float, Int)] = []
        for hit in tree.crossings(from: origin, along: simd_normalize(direction)) {
            // A ray through an edge meets both triangles beside it.
            if let last = result.last, hit.distance - last.0 < 1e-4, last.1 == hit.direction { continue }
            result.append((hit.distance, hit.direction))
        }
        return result.map(\.0)
    }

    func contains(_ point: SIMD3<Float>) -> Bool {
        // A direction unlikely to run along a face or through an edge.
        hits(from: point, direction: SIMD3(0.5773, 0.5791, 0.5757)).count % 2 == 1
    }

    var summary: JSONValue {
        [
            "bbox_min": Self.json(minimum), "bbox_max": Self.json(maximum), "size": Self.json(size),
            "volume_mm3": Self.json(volume), "surface_area_mm2": Self.json(surfaceArea),
            "shell_count": .int(shellCount), "manifold": .bool(isManifold),
            "triangle_count": .int(triangleCount),
        ]
    }

    private static func json(_ value: Double) -> JSONValue { .double((value * 10_000).rounded() / 10_000) }
    private static func json(_ value: SIMD3<Float>) -> JSONValue {
        [json(Double(value.x)), json(Double(value.y)), json(Double(value.z))]
    }

    static func vector(_ value: JSONValue?) -> SIMD3<Float>? {
        guard let parts = value?.arrayValue?.compactMap(\.doubleValue), parts.count == 3 else { return nil }
        return SIMD3(Float(parts[0]), Float(parts[1]), Float(parts[2]))
    }

    /// One of `inspect_geometry`'s checks.
    func run(_ check: JSONValue) -> JSONValue {
        let type = check["type"]?.stringValue ?? ""
        let label = check["label"]?.stringValue ?? type
        let tolerance = check["tolerance"]?.doubleValue ?? 0.05
        func result(_ pass: Bool, measured: JSONValue, expected: JSONValue) -> JSONValue {
            ["label": .string(label), "pass": .bool(pass), "measured": measured, "expected": expected]
        }
        func invalid(_ reason: String) -> JSONValue {
            ["label": .string(label), "pass": false, "error": .string(reason)]
        }
        func within(_ a: Float, _ b: Float) -> Bool { abs(Double(a - b)) <= tolerance + 1e-5 }

        switch type {
        case "bbox_size", "bbox_min", "bbox_max":
            let measured = type == "bbox_size" ? size : type == "bbox_min" ? minimum : maximum
            guard let expected = Self.vector(check["expected"]) else {
                return invalid("`expected` needs 3 numbers.")
            }
            let pass = (0..<3).allSatisfy { within(measured[$0], expected[$0]) }
            return result(pass, measured: Self.json(measured), expected: Self.json(expected))
        case "volume":
            let low = check["min"]?.doubleValue ?? -.infinity
            let high = check["max"]?.doubleValue ?? .infinity
            return result(
                volume >= low && volume <= high,
                measured: Self.json(volume),
                expected: ["min": check["min"] ?? .null, "max": check["max"] ?? .null]
            )
        case "shell_count":
            guard let expected = check["equals"]?.intValue else { return invalid("`equals` is missing.") }
            return result(shellCount == expected, measured: .int(shellCount), expected: .int(expected))
        case "manifold":
            return result(isManifold, measured: .bool(isManifold), expected: true)
        case "point_inside":
            guard let point = Self.vector(check["point"]) else { return invalid("`point` needs 3 numbers.") }
            let expected = check["expected"]?.boolValue ?? true
            let inside = contains(point)
            return result(inside == expected, measured: .bool(inside), expected: .bool(expected))
        case "ray":
            guard let origin = Self.vector(check["origin"]), let direction = Self.vector(check["direction"]),
                simd_length(direction) > 0
            else { return invalid("`origin` and a non-zero `direction` are needed.") }
            let measured = hits(from: origin, direction: direction)
            let values = JSONValue.array(measured.map { Self.json(Double($0)) })
            guard let expected = check["expected_hits"]?.arrayValue?.compactMap(\.doubleValue) else {
                return result(true, measured: values, expected: .null)
            }
            let pass =
                expected.count == measured.count
                && zip(measured, expected).allSatisfy { within($0, Float($1)) }
            return result(pass, measured: values, expected: .array(expected.map { .double($0) }))
        default:
            return invalid("Unknown check type.")
        }
    }
}
