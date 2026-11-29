import simd

/// What there is to dimension in a mesh: its overall size, the steps between its
/// square faces, its circles and arcs, and where those are centered.
///
/// Follows ASME Y14.5 in what it leaves out: nothing is dimensioned twice, steps and
/// centers are measured from one datum per axis (the model's lowest face), and
/// repeated features share one callout, as in "4× ⌀3". Evenly spaced centers are
/// located once and then given by their spacing, as in "5× 0.25".
nonisolated struct ModelDimensions: Sendable {
    /// A distance along one axis.
    struct Linear: Sendable {
        enum Kind: Sendable { case overall, step, center }

        var kind: Kind
        var axis: Int
        var from, to: Float
        /// Points on the model at either end, where extension lines can start.
        var start, end: [SIMD3<Float>]
        /// For a center: the axis the circle turns around.
        var normal: Int?
        /// For a pattern: how many equal spaces make up the length.
        var spaces: Int?
        /// The distance is halfway across the model, which the eye takes as given.
        var isCentered = false

        var length: Float { to - from }

        var text: String {
            guard let spaces else { return ModelDimensions.format(length) }
            return "\(spaces)× \(ModelDimensions.format(length / Float(spaces)))"
        }
    }

    /// One circle or arc of the model.
    struct Circle: Sendable {
        var center: SIMD3<Float>
        var radius: Float
        /// Unit normal of its plane, with its largest part positive.
        var normal: SIMD3<Float>
        /// Radians of it that the model has.
        var sweep: Float
        /// The model's points along it.
        var points: [SIMD3<Float>]
    }

    /// A diameter or radius, for every circle that is alike.
    struct Round: Sendable {
        var radius: Float
        var isFull: Bool
        /// How many features have it; each may show as several circles, as both ends of
        /// a hole do.
        var count: Int
        var circles: [Circle]

        var text: String {
            let size =
                isFull ? "⌀" + ModelDimensions.format(radius * 2) : "R" + ModelDimensions.format(radius)
            return count > 1 ? "\(count)× \(size)" : size
        }
    }

    var linear: [Linear] = []
    var rounds: [Round] = []
    var minimum = SIMD3<Float>()
    var maximum = SIMD3<Float>()
    /// The surface, to tell what is hidden behind what.
    var triangles = TriangleTree([])
    var surface: [Triangle] = []

    /// To three places, enough for the eighths of an inch, without trailing zeros.
    static func format(_ value: Float) -> String {
        let thousandths = Int((Double(abs(value)) * 1000).rounded())
        let (whole, part) = thousandths.quotientAndRemainder(dividingBy: 1000)
        guard part != 0 else { return "\(whole)" }
        var digits = String(String(1000 + part).dropFirst())
        while digits.hasSuffix("0") { digits.removeLast() }
        return "\(whole).\(digits)"
    }

    init() {}

    /// - Parameter isFlat: the model is a 2D drawing shown as a slab, whose thickness
    ///   means nothing.
    init(mesh: Mesh, isFlat: Bool = false) {
        let vertices = mesh.vertices
        guard vertices.count >= 3 else { return }
        minimum = mesh.minimum
        maximum = mesh.maximum
        surface = stride(from: 0, to: vertices.count - 2, by: 3).map {
            Triangle(a: vertices[$0].position, b: vertices[$0 + 1].position, c: vertices[$0 + 2].position)
        }
        triangles = TriangleTree(surface)
        let tolerance = max(mesh.radius * 1e-4, 1e-5)
        let axes = isFlat ? [0, 1] : [0, 1, 2]

        let circles = Self.circles(in: mesh.edges, tolerance: tolerance)
        rounds = Self.rounds(circles, tolerance: tolerance)

        var levels: [[(value: Float, points: [SIMD3<Float>])]] = [[], [], []]
        for axis in axes {
            levels[axis] = Self.levels(of: surface, axis: axis, size: mesh.size, tolerance: tolerance)
        }

        // A diameter across the whole model already says how big it is, and where its
        // center is.
        var spanned = Set<Int>()
        for axis in axes {
            let isSpanned = rounds.contains { round in
                round.isFull
                    && round.circles.contains { circle in
                        abs(circle.normal[axis]) < 0.01
                            && abs(circle.radius * 2 - mesh.size[axis]) < mesh.size[axis] * 0.02
                            && abs(circle.center[axis] - mesh.center[axis]) < mesh.size[axis] * 0.02
                    }
            }
            if isSpanned { spanned.insert(axis) }
        }

        for axis in axes where mesh.size[axis] > tolerance && !spanned.contains(axis) {
            func extreme(_ value: Float) -> [SIMD3<Float>] {
                Self.thinned(
                    vertices.lazy.map(\.position).filter { abs($0[axis] - value) <= tolerance }
                )
            }
            linear.append(
                Linear(
                    kind: .overall,
                    axis: axis,
                    from: minimum[axis],
                    to: maximum[axis],
                    start: extreme(minimum[axis]),
                    end: extreme(maximum[axis])
                )
            )
        }

        for axis in axes {
            let datum = Self.thinned(
                vertices.lazy.map(\.position).filter { abs($0[axis] - mesh.minimum[axis]) <= tolerance }
            )
            var taken = [minimum[axis], maximum[axis]]
            if spanned.contains(axis) { taken.append(mesh.center[axis]) }
            func isNew(_ value: Float) -> Bool {
                !taken.contains { abs($0 - value) <= tolerance * 10 }
            }
            for level in levels[axis] where isNew(level.value) {
                taken.append(level.value)
                linear.append(
                    Linear(
                        kind: .step,
                        axis: axis,
                        from: minimum[axis],
                        to: level.value,
                        start: datum,
                        end: level.points
                    )
                )
            }
            // Three or more centers in even steps: where they begin, and the step.
            for round in rounds where round.isFull {
                let centers = round.circles.filter {
                    Self.principalAxis($0.normal).map { $0 != axis } ?? false
                }
                var values: [Float] = []
                for value in centers.map({ $0.center[axis] }).sorted()
                where values.last.map({ value - $0 > tolerance * 10 }) ?? true {
                    values.append(value)
                }
                guard values.count >= 3, let first = values.first, let last = values.last,
                    let normal = Self.principalAxis(centers[0].normal)
                else { continue }
                let step = (last - first) / Float(values.count - 1)
                let isEven = zip(values, values.dropFirst()).allSatisfy {
                    abs($1 - $0 - step) <= tolerance * 10
                }
                guard isEven else { continue }
                func at(_ value: Float) -> [SIMD3<Float>] {
                    centers.map(\.center).filter { abs($0[axis] - value) <= tolerance * 10 }
                }
                if isNew(first), first > minimum[axis] {
                    linear.append(
                        Linear(
                            kind: .center,
                            axis: axis,
                            from: minimum[axis],
                            to: first,
                            start: datum,
                            end: at(first),
                            normal: normal
                        )
                    )
                }
                linear.append(
                    Linear(
                        kind: .center,
                        axis: axis,
                        from: first,
                        to: last,
                        start: at(first),
                        end: at(last),
                        normal: normal,
                        spaces: values.count - 1
                    )
                )
                // The pattern accounts for all of them.
                taken += values
            }
            for round in rounds where round.isFull {
                for circle in round.circles {
                    guard let normal = Self.principalAxis(circle.normal), normal != axis,
                        isNew(circle.center[axis]), circle.center[axis] > minimum[axis]
                    else { continue }
                    taken.append(circle.center[axis])
                    linear.append(
                        Linear(
                            kind: .center,
                            axis: axis,
                            from: minimum[axis],
                            to: circle.center[axis],
                            start: datum,
                            // Every end of the hole, so one that can be seen is used.
                            end: round.circles
                                .filter { abs($0.center[axis] - circle.center[axis]) <= tolerance * 10 }
                                .map(\.center),
                            normal: normal,
                            isCentered: abs(circle.center[axis] - mesh.center[axis]) <= tolerance * 10
                        )
                    )
                }
            }
        }
    }

    static func principalAxis(_ normal: SIMD3<Float>) -> Int? {
        (0..<3).first { abs(normal[$0]) > 0.999 }
    }

    /// At most a few hundred of the points, spread over them all.
    private static func thinned(_ points: some Sequence<SIMD3<Float>>) -> [SIMD3<Float>] {
        var seen = Set<SIMD3<Float>>()
        let unique = points.filter { seen.insert($0).inserted }
        let step = max(1, unique.count / 256)
        return stride(from: 0, to: unique.count, by: step).map { unique[$0] }
    }

    /// Where faces square to `axis` lie along it, leaving out slivers.
    private static func levels(
        of surface: [Triangle],
        axis: Int,
        size: SIMD3<Float>,
        tolerance: Float
    ) -> [(value: Float, points: [SIMD3<Float>])] {
        var found: [Int: (value: Float, area: Float, points: [SIMD3<Float>])] = [:]
        for triangle in surface {
            let cross = simd_cross(triangle.b - triangle.a, triangle.c - triangle.a)
            let length = simd_length(cross)
            guard length > 0, abs(cross[axis]) > length * 0.99999 else { continue }
            let value = triangle.a[axis]
            let key = Int((value / (tolerance * 4)).rounded())
            let at =
                found[key] != nil
                ? key : found[key - 1] != nil ? key - 1 : found[key + 1] != nil ? key + 1 : key
            var level = found[at] ?? (value, 0, [])
            level.area += length / 2
            level.points += [triangle.a, triangle.b, triangle.c]
            found[at] = level
        }
        let across = size[(axis + 1) % 3] * size[(axis + 2) % 3]
        return found.values
            .filter { $0.area >= across * 0.002 }
            .sorted { $0.value < $1.value }
            .map { ($0.value, thinned($0.points)) }
    }

    // MARK: - Circles

    /// Circles and arcs along the mesh's sharp edges.
    static func circles(in edges: [MeshEdges.Edge], tolerance: Float) -> [Circle] {
        var ids: [SIMD3<Float>: Int] = [:]
        var points: [SIMD3<Float>] = []
        var neighbors: [[Int]] = []
        func id(_ point: SIMD3<Float>) -> Int {
            if let id = ids[point] { return id }
            ids[point] = points.count
            points.append(point)
            neighbors.append([])
            return points.count - 1
        }
        for edge in edges where edge.isSharp == 1 {
            let a = id(SIMD3(edge.ax, edge.ay, edge.az))
            let b = id(SIMD3(edge.bx, edge.by, edge.bz))
            guard a != b else { continue }
            neighbors[a].append(b)
            neighbors[b].append(a)
        }

        var used = Set<SIMD2<Int>>()
        func walk(from start: Int, to second: Int) -> [Int]? {
            guard used.insert(SIMD2(min(start, second), max(start, second))).inserted else { return nil }
            var chain = [start, second]
            var (previous, current) = (start, second)
            while neighbors[current].count == 2, current != start {
                let next = neighbors[current][0] == previous ? neighbors[current][1] : neighbors[current][0]
                guard used.insert(SIMD2(min(current, next), max(current, next))).inserted else { break }
                chain.append(next)
                (previous, current) = (current, next)
            }
            return chain
        }

        var chains: [[Int]] = []
        // Open chains first, from where they end or branch, then the loops left over.
        for branching in [true, false] {
            for start in points.indices where (neighbors[start].count != 2) == branching {
                for second in neighbors[start] {
                    if let chain = walk(from: start, to: second) { chains.append(chain) }
                }
            }
        }
        return chains.flatMap { arcs(along: $0.map { points[$0] }, tolerance: tolerance) }
    }

    private typealias Fit = (center: SIMD3<Float>, radius: Float, normal: SIMD3<Float>)

    /// The runs of a line through `path` that lie on a circle in even steps.
    private static func arcs(along path: [SIMD3<Float>], tolerance: Float) -> [Circle] {
        var path = path
        let isClosed = path.count > 3 && path.first == path.last
        if isClosed { path.removeLast() }
        // Points that cuts leave in the middle of a straight side are not corners.
        var index = isClosed ? 0 : 1
        while path.count > 2, index < (isClosed ? path.count : path.count - 1) {
            let before = path[(index + path.count - 1) % path.count]
            let after = path[(index + 1) % path.count]
            let (u, v) = (path[index] - before, after - path[index])
            if simd_length(simd_cross(u, v)) <= 1e-4 * simd_length(u) * simd_length(v), simd_dot(u, v) > 0 {
                path.remove(at: index)
            } else {
                index += 1
            }
        }
        let count = path.count
        guard count >= 5 else { return [] }

        /// The circle through a point and the two beside it, if they turn gently.
        /// The circle through three points, and which way they go around it.
        func through(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> Fit? {
            let (p, q) = (a - c, b - c)
            let n = simd_cross(p, q)
            let square = simd_length_squared(n)
            guard square > 1e-12 * simd_length_squared(p) * simd_length_squared(q) else { return nil }
            let offset =
                simd_cross(simd_length_squared(p) * q - simd_length_squared(q) * p, n) / (2 * square)
            var normal = simd_normalize(simd_cross(b - a, c - b))
            let largest = (0..<3).max { abs(normal[$0]) < abs(normal[$1]) } ?? 2
            if normal[largest] < 0 { normal = -normal }
            return (c + offset, simd_length(offset), normal)
        }
        /// The circle through a point and the two beside it, if they turn gently.
        func fit(_ i: Int) -> Fit? {
            guard isClosed || (i > 0 && i < count - 1) else { return nil }
            let a = path[(i + count - 1) % count]
            let b = path[i]
            let c = path[(i + 1) % count]
            let (u, v) = (b - a, c - b)
            let (first, second) = (simd_length(u), simd_length(v))
            guard first > 0, second > 0, max(first, second) < min(first, second) * 1.5 else { return nil }
            // At most 46°, so squares and hexagons are not taken for circles.
            guard simd_dot(u, v) / (first * second) > 0.694 else { return nil }
            return through(a, b, c)
        }
        let fits = (0..<count).map(fit)
        func agree(_ i: Int, _ j: Int) -> Bool {
            guard let a = fits[i], let b = fits[j] else { return false }
            let slack = max(a.radius * 0.01, tolerance)
            return abs(a.radius - b.radius) <= slack && simd_distance(a.center, b.center) <= slack
                && simd_dot(a.normal, b.normal) > 0.999
        }

        func circle(_ run: [Int]) -> Circle? {
            let points = run.map { path[$0] }
            // Points far apart, so rounding in the mesh barely moves the result.
            let third = (points.first == points.last ? points.count - 1 : points.count) / 3
            let last = points.first == points.last ? third * 2 : points.count - 1
            guard
                let fit = through(
                    points[0],
                    points[points.first == points.last ? third : last / 2],
                    points[last]
                )
            else { return nil }
            var sweep: Float = 0
            for (a, b) in zip(points, points.dropFirst()) {
                sweep += 2 * asin(min(1, simd_distance(a, b) / (2 * fit.radius)))
            }
            guard sweep > 0.7 else { return nil }
            return Circle(
                center: fit.center,
                radius: fit.radius,
                normal: fit.normal,
                sweep: sweep,
                points: points
            )
        }

        // A loop that is round all the way is one circle.
        let breaks = (0..<count).filter { !agree($0, ($0 + 1) % count) }
        if isClosed, breaks.isEmpty, fits[0] != nil {
            return count >= 8 ? circle(Array(0..<count) + [0]).map { [$0] } ?? [] : []
        }
        // Otherwise start just after a break, so no run is split by the loop's seam.
        let start = isClosed ? ((breaks.first ?? 0) + 1) % count : 0
        var result: [Circle] = []
        var run: [Int] = []
        func finish() {
            defer { run = [] }
            // Fewer than four segments could be chamfers.
            guard run.count >= 3, let first = run.first, let last = run.last else { return }
            let all = [(first + count - 1) % count] + run + [(last + 1) % count]
            if let found = circle(all) { result.append(found) }
        }
        for step in 0..<count {
            let i = (start + step) % count
            if let previous = run.last, !agree(previous, i) { finish() }
            if fits[i] != nil { run.append(i) }
        }
        finish()
        return result
    }

    /// Circles gathered into callouts.
    private static func rounds(_ circles: [Circle], tolerance: Float) -> [Round] {
        let slack = tolerance * 20
        // First the circles around one line with one radius: the rims of one feature.
        var features: [[Circle]] = []
        for circle in circles {
            let index = features.firstIndex { feature in
                let other = feature[0]
                let between = circle.center - other.center
                return abs(other.radius - circle.radius) <= slack
                    && simd_dot(other.normal, circle.normal) > 0.999
                    && simd_length(between - circle.normal * simd_dot(between, circle.normal)) <= slack
            }
            if let index {
                features[index].append(circle)
            } else {
                features.append([circle])
            }
        }
        var rounds: [Round] = []
        for feature in features {
            let first = feature[0]
            // A circle that other edges cross arrives in pieces.
            let isFull = feature.contains { circle in
                feature
                    .filter { simd_distance($0.center, circle.center) <= slack }
                    .reduce(0) { $0 + $1.sweep } > 6
            }
            let index = rounds.firstIndex {
                $0.isFull == isFull && abs($0.radius - first.radius) <= slack
                    && simd_dot($0.circles[0].normal, first.normal) > 0.999
            }
            if let index {
                rounds[index].count += 1
                rounds[index].circles += feature
            } else {
                rounds.append(Round(radius: first.radius, isFull: isFull, count: 1, circles: feature))
            }
        }
        return rounds
    }
}
