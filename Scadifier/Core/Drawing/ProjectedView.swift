import simd

/// A model seen square on, as the lines a drawing shows: those in sight, and those
/// behind surfaces. Coordinates are the model's units, across and up the view.
nonisolated struct ProjectedView: Sendable {
    enum Direction: CaseIterable, Sendable {
        case front, top, right

        /// Across the view, up it, and toward the eye.
        var axes: (right: SIMD3<Float>, up: SIMD3<Float>, back: SIMD3<Float>) {
            switch self {
            case .front: (SIMD3(1, 0, 0), SIMD3(0, 0, 1), SIMD3(0, -1, 0))
            case .top: (SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1))
            case .right: (SIMD3(0, 1, 0), SIMD3(0, 0, 1), SIMD3(1, 0, 0))
            }
        }
    }

    var visible: [[SIMD2<Float>]] = []
    var hidden: [[SIMD2<Float>]] = []
    var minimum = SIMD2<Float>()
    var maximum = SIMD2<Float>()

    var size: SIMD2<Float> { maximum - minimum }

    /// Front, top and right views, in that order.
    @concurrent
    static func standard(of mesh: Mesh) async -> [ProjectedView] {
        let surface = TriangleTree(
            stride(from: 0, to: max(0, mesh.vertices.count - 2), by: 3).map {
                Triangle(
                    a: mesh.vertices[$0].position,
                    b: mesh.vertices[$0 + 1].position,
                    c: mesh.vertices[$0 + 2].position
                )
            }
        )
        return Direction.allCases.map { ProjectedView(of: mesh, from: $0, surface: surface) }
    }

    init() {}

    private init(of mesh: Mesh, from direction: Direction, surface: TriangleTree) {
        let (right, up, back) = direction.axes
        func flat(_ point: SIMD3<Float>) -> SIMD2<Float> {
            SIMD2(simd_dot(point, right), simd_dot(point, up))
        }
        let (a, b) = (flat(mesh.minimum), flat(mesh.maximum))
        minimum = simd_min(a, b)
        maximum = simd_max(a, b)

        let extent = max(simd_length(mesh.size), 1e-6)
        // A sample is taken to each side of a line, so that a face the line lies on, or
        // runs along, does not hide it. Nearer hits than `clearance` are that face.
        let aside = extent * 2e-5
        let clearance = extent * 5e-4
        let spacing = extent / 600
        var seen = LineSet(extent: extent)
        var unseen = LineSet(extent: extent)

        for edge in mesh.edges {
            if edge.isSharp == 0 {
                // Part of the outline only where the surface turns out of sight.
                let first = simd_dot(SIMD3(edge.mx, edge.my, edge.mz), back) > 1e-4
                let second = simd_dot(SIMD3(edge.nx, edge.ny, edge.nz), back) > 1e-4
                if first == second { continue }
            }
            let start = SIMD3(edge.ax, edge.ay, edge.az)
            let end = SIMD3(edge.bx, edge.by, edge.bz)
            let (from, to) = (flat(start), flat(end))
            let length = simd_distance(from, to)
            // Seen end on.
            guard length > extent * 1e-5 else { continue }
            let along = (to - from) / length
            let sideways = (right * -along.y + up * along.x) * aside

            func isVisible(_ share: Float) -> Bool {
                let point = start + (end - start) * share
                return [point + sideways, point - sideways].contains { origin in
                    surface.nearestCrossing(from: origin + back * clearance, along: back, within: .infinity)
                        == nil
                }
            }
            func add(_ low: Float, _ high: Float, _ visible: Bool) {
                let segment = (from + (to - from) * low, from + (to - from) * high)
                if visible { seen.add(segment) } else { unseen.add(segment) }
            }

            let count = max(2, min(200, Int((length / spacing).rounded(.up))))
            var runStart: Float = 0
            var previous = (share: 0.5 / Float(count), visible: isVisible(0.5 / Float(count)))
            for index in 1..<count {
                let share = (Float(index) + 0.5) / Float(count)
                let visible = isVisible(share)
                if visible != previous.visible {
                    // Closes in on where the line goes out of sight.
                    var (low, high) = (previous.share, share)
                    for _ in 0..<8 {
                        let middle = (low + high) / 2
                        if isVisible(middle) == previous.visible { low = middle } else { high = middle }
                    }
                    add(runStart, high, previous.visible)
                    runStart = high
                }
                previous = (share, visible)
            }
            add(runStart, 1, previous.visible)
        }

        visible = seen.paths()
        // A line behind one in sight is not drawn.
        hidden = unseen.paths(without: seen)
    }
}

/// Segments gathered by the line they lie on, so that overlapping ones are drawn once.
nonisolated private struct LineSet {
    private struct Key: Hashable {
        var angle: Int
        var offset: Int
    }

    private struct Line {
        var along: SIMD2<Float>
        var offset: Float
        var spans: [ClosedRange<Float>] = []
    }

    private var lines: [Key: Line] = [:]
    private let tolerance: Float

    init(extent: Float) {
        tolerance = extent * 2e-4
    }

    mutating func add(_ segment: (SIMD2<Float>, SIMD2<Float>)) {
        var along = segment.1 - segment.0
        let length = simd_length(along)
        guard length > 0 else { return }
        along /= length
        // One direction for each line, whichever way the segment ran.
        if along.x < -1e-4 || (abs(along.x) <= 1e-4 && along.y < 0) { along = -along }
        let normal = SIMD2(-along.y, along.x)
        let offset = simd_dot(segment.0, normal)
        let key = Key(
            angle: Int((atan2(along.y, along.x) * 2000).rounded()),
            offset: Int((offset / tolerance).rounded())
        )
        var line = lines[key] ?? Line(along: along, offset: offset)
        let a = simd_dot(segment.0, line.along)
        let b = simd_dot(segment.1, line.along)
        line.spans.append(min(a, b)...max(a, b))
        lines[key] = line
    }

    private func merged(_ spans: [ClosedRange<Float>]) -> [ClosedRange<Float>] {
        var result: [ClosedRange<Float>] = []
        for span in spans.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = result.last, span.lowerBound <= last.upperBound + tolerance {
                result[result.count - 1] = last.lowerBound...max(last.upperBound, span.upperBound)
            } else {
                result.append(span)
            }
        }
        return result
    }

    /// The segments joined end to end, leaving out what `cover` already has.
    func paths(without cover: LineSet? = nil) -> [[SIMD2<Float>]] {
        var segments: [(SIMD2<Float>, SIMD2<Float>)] = []
        for (key, line) in lines {
            var spans = merged(line.spans)
            for taken in cover.map({ $0.merged($0.lines[key]?.spans ?? []) }) ?? [] {
                spans = spans.flatMap { span -> [ClosedRange<Float>] in
                    guard span.overlaps(taken) else { return [span] }
                    var rest: [ClosedRange<Float>] = []
                    if taken.lowerBound - span.lowerBound > tolerance {
                        rest.append(span.lowerBound...taken.lowerBound)
                    }
                    if span.upperBound - taken.upperBound > tolerance {
                        rest.append(taken.upperBound...span.upperBound)
                    }
                    return rest
                }
            }
            let normal = SIMD2(-line.along.y, line.along.x)
            segments += spans.map {
                (
                    line.along * $0.lowerBound + normal * line.offset,
                    line.along * $0.upperBound + normal * line.offset
                )
            }
        }
        return chained(segments)
    }

    /// Joined where just two segments meet, so dashes run on around curves.
    private func chained(_ segments: [(SIMD2<Float>, SIMD2<Float>)]) -> [[SIMD2<Float>]] {
        func node(_ point: SIMD2<Float>) -> SIMD2<Int> {
            SIMD2(Int((point.x / (tolerance * 2)).rounded()), Int((point.y / (tolerance * 2)).rounded()))
        }
        var meeting: [SIMD2<Int>: [Int]] = [:]
        for (index, segment) in segments.enumerated() {
            meeting[node(segment.0), default: []].append(index)
            meeting[node(segment.1), default: []].append(index)
        }
        var used = [Bool](repeating: false, count: segments.count)
        func extend(_ path: inout [SIMD2<Float>]) {
            while let end = path.last, let here = meeting[node(end)], here.count == 2,
                let next = here.first(where: { !used[$0] })
            {
                used[next] = true
                let (a, b) = segments[next]
                path.append(node(a) == node(end) ? b : a)
            }
        }
        var paths: [[SIMD2<Float>]] = []
        for index in segments.indices where !used[index] {
            used[index] = true
            var path = [segments[index].0, segments[index].1]
            extend(&path)
            path.reverse()
            extend(&path)
            paths.append(path)
        }
        return paths
    }
}
