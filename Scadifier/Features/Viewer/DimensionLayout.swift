import CoreGraphics
import simd

/// Where each dimension goes on screen for one view of a model.
///
/// Only what can be seen is dimensioned. Dimensions are placed one at a time, each
/// where it crowds the model and those before it least, and left out if there is no
/// such room. Points are measured from the view's top left corner.
nonisolated struct DimensionLayout {
    /// Where one dimension was put among the places it could go.
    struct Choice: Hashable, Sendable {
        var first, second, third, fourth: Int
    }

    struct Annotation: Sendable {
        /// Tells which dimension of the model this is.
        var id: Int
        var choice: Choice
        var text: String
        /// The middle of the text.
        var label: CGPoint
        var lines: [(CGPoint, CGPoint)]
        /// Where each arrowhead's tip is, and which way it points.
        var arrows: [(tip: CGPoint, direction: CGVector)]
    }

    /// More than this and a view is too busy to read, so the least important are
    /// left out.
    static let limit = 8
    /// This many diameters and radii rank right after the overall size.
    private static let leadingRounds = 3

    static let fontSize: CGFloat = 11
    private static let textHeight: CGFloat = 14
    /// From the model to the first dimension line, and from one line to the next.
    private static let firstGap: Float = 26
    private static let nextGap: Float = 22
    private static let tiers = 7
    private static let arrow: CGFloat = 9
    /// Shorter on screen than this and a dimension cannot be read.
    private static let shortest: CGFloat = 14
    /// How much better another place must score for a dimension to move there, so
    /// that they hold still while the model is turned.
    private static let loyalty: CGFloat = 80

    private enum Line {
        case dimension, extensionLine, leader
    }

    private struct Segment {
        var a, b: CGPoint
        var kind: Line
    }

    /// What is already known to be seen or hidden, as many places share points.
    private final class Sight {
        var isVisible: [SIMD3<Float>: Bool] = [:]
    }

    private let dimensions: ModelDimensions
    private let camera: OrbitCamera
    private let size: CGSize
    private let transform: simd_float4x4
    private var coverage: Coverage
    private var labels: [CGRect]
    private var drawn: [Segment] = []
    private let previous: [Int: Choice]
    private let excluded: Set<Int>
    private let sight = Sight()

    /// - Parameters:
    ///   - reserved: parts of the view that something else covers.
    ///   - previous: what was shown a moment ago, to stay close to.
    ///   - excluded: dimensions not to place, such as those another view already has.
    static func annotations(
        for dimensions: ModelDimensions,
        camera: OrbitCamera,
        size: CGSize,
        reserved: [CGRect] = [],
        previous: [Annotation] = [],
        excluding excluded: Set<Int> = []
    ) -> [Annotation] {
        guard !dimensions.surface.isEmpty, size.width > 50, size.height > 50 else { return [] }
        var layout = DimensionLayout(dimensions, camera, size, reserved, previous, excluded)
        return layout.place()
    }

    private init(
        _ dimensions: ModelDimensions,
        _ camera: OrbitCamera,
        _ size: CGSize,
        _ reserved: [CGRect],
        _ previous: [Annotation],
        _ excluded: Set<Int>
    ) {
        self.excluded = excluded
        self.previous = Dictionary(previous.map { ($0.id, $0.choice) }) { first, _ in first }
        self.dimensions = dimensions
        self.camera = camera
        self.size = size
        let radius = simd_distance(dimensions.maximum, dimensions.minimum) / 2
        let center = (dimensions.maximum + dimensions.minimum) / 2
        transform =
            camera.projectionMatrix(
                aspect: Float(size.width / size.height),
                reach: (radius + simd_distance(center, camera.target)) * 4 + camera.distance
            ) * camera.viewMatrix
        labels = reserved
        coverage = Coverage(size: size)
        for triangle in dimensions.surface {
            guard let a = project(triangle.a), let b = project(triangle.b), let c = project(triangle.c)
            else { continue }
            coverage.fill(a, b, c)
        }
    }

    private func project(_ point: SIMD3<Float>) -> CGPoint? {
        let clip = transform * SIMD4(point, 1)
        guard clip.w > 0 else { return nil }
        return CGPoint(
            x: CGFloat(clip.x / clip.w + 1) / 2 * size.width,
            y: CGFloat(1 - clip.y / clip.w) / 2 * size.height
        )
    }

    private func isVisible(_ point: SIMD3<Float>) -> Bool {
        if let known = sight.isVisible[point] { return known }
        let toward = camera.isOrthographic ? camera.back : simd_normalize(camera.eye - point)
        let nudge = max(simd_distance(dimensions.maximum, dimensions.minimum) * 1e-3, 1e-4)
        let isVisible =
            dimensions.triangles.nearestCrossing(
                from: point + toward * nudge,
                along: toward,
                within: .greatestFiniteMagnitude
            ) == nil
        sight.isVisible[point] = isVisible
        return isVisible
    }

    private func isInView(_ point: CGPoint) -> Bool {
        CGRect(origin: .zero, size: size).contains(point)
    }

    /// Whether any of the points is both in the view and not hidden.
    private func anyVisible(_ points: [SIMD3<Float>]) -> Bool {
        let step = max(1, points.count / 24)
        return stride(from: 0, to: points.count, by: step).contains {
            project(points[$0]).map(isInView) == true && isVisible(points[$0])
        }
    }

    /// Something that could be dimensioned, and how much it matters.
    private struct Item {
        var id: Int
        /// Lower matters more; between equals, the larger.
        var rank: Int
        var size: Float
        var linear: ModelDimensions.Linear?
        var round: ModelDimensions.Round?
    }

    /// What can be seen, most important first: the overall size, the main diameters,
    /// patterns, other sizes and positions, and last what is plainly centered.
    private func items() -> [Item] {
        var items: [Item] = dimensions.linear.enumerated().compactMap { id, dimension in
            guard let points = ends(dimension), distance(points.0, points.1) >= Self.shortest,
                anyVisible(dimension.start), anyVisible(dimension.end)
            else { return nil }
            let rank =
                dimension.kind == .overall ? 0 : dimension.spaces != nil ? 2 : dimension.isCentered ? 4 : 3
            return Item(id: id, rank: rank, size: dimension.length, linear: dimension)
        }
        let rounds = dimensions.rounds.enumerated()
            .map { index, round in
                (index, round, round.radius * Float(round.count).squareRoot())
            }
            .sorted { $0.2 > $1.2 }
        for (order, (index, round, size)) in rounds.enumerated() {
            items.append(
                Item(
                    id: dimensions.linear.count + index,
                    rank: order < Self.leadingRounds ? 1 : 3,
                    size: size,
                    round: round
                )
            )
        }
        return items.sorted { ($0.rank, -$0.size) < ($1.rank, -$1.size) }
    }

    private mutating func place() -> [Annotation] {
        var waiting = items().filter { !excluded.contains($0.id) }[...]
        var result: [Annotation] = []
        // As many as there is room for; any that find none give up their turn.
        while result.count < Self.limit, !waiting.isEmpty {
            let batch = waiting.prefix(Self.limit - result.count)
            waiting = waiting.dropFirst(batch.count)
            // Smaller ones first, nearest the model, so that longer ones go outside
            // them and extension lines do not cross dimension lines. Leaders last.
            let ordered = batch.sorted {
                ($0.round == nil ? 0 : 1, $0.rank == 0 ? 1 : 0, $0.size)
                    < ($1.round == nil ? 0 : 1, $1.rank == 0 ? 1 : 0, $1.size)
            }
            for item in ordered {
                if let dimension = item.linear, let annotation = place(dimension, id: item.id) {
                    result.append(annotation)
                } else if let round = item.round, let annotation = place(round, id: item.id) {
                    result.append(annotation)
                }
            }
        }
        return result
    }

    /// Where the two ends of a dimension are on screen, near enough to judge its size.
    private func ends(_ dimension: ModelDimensions.Linear) -> (CGPoint, CGPoint)? {
        guard var a = dimension.end.first else { return nil }
        var b = a
        a[dimension.axis] = dimension.from
        b[dimension.axis] = dimension.to
        guard let first = project(a), let second = project(b) else { return nil }
        return (first, second)
    }

    // MARK: - Linear dimensions

    private struct Candidate {
        var annotation: Annotation
        var label: CGRect
        var segments: [Segment]
        var score: CGFloat
    }

    private mutating func place(_ dimension: ModelDimensions.Linear, id: Int) -> Annotation? {
        let axis = dimension.axis
        let others = [(axis + 1) % 3, (axis + 2) % 3]
        var best: Candidate?
        // The line stands off the model along `out`, in the plane where `flat` is fixed.
        for out in others {
            let flat = others[0] + others[1] - out
            // A center is measured in the plane of its circle.
            if let normal = dimension.normal, normal != flat { continue }
            let heights: [Float]
            if dimension.normal != nil {
                heights = Set(dimension.end.map { $0[flat] }).sorted()
            } else {
                let values = dimension.end.map { $0[flat] }
                heights = Set([values.min(), values.max()].compactMap { $0 }).sorted()
            }
            for (level, height) in heights.enumerated() {
                guard
                    let start = anchor(dimension.start, out: out, flat: flat, height: height),
                    let end = anchor(dimension.end, out: out, flat: flat, height: height)
                else { continue }
                for sign in [Float(1), -1] {
                    for tier in 0..<Self.tiers {
                        let choice = Choice(first: out, second: level, third: Int(sign), fourth: tier)
                        guard
                            let candidate = candidate(
                                dimension,
                                id: id,
                                choice: choice,
                                below: best?.score ?? .infinity,
                                out: out,
                                flat: flat,
                                height: height,
                                sign: sign,
                                tier: tier,
                                anchors: (start(sign), end(sign))
                            )
                        else { continue }
                        best = candidate
                    }
                }
            }
        }
        return take(best)
    }

    /// Of `points`, the ones nearest the plane at `height`; then, for each side, the
    /// one furthest toward it.
    private func anchor(
        _ points: [SIMD3<Float>],
        out: Int,
        flat: Int,
        height: Float
    ) -> ((Float) -> SIMD3<Float>)? {
        guard let nearest = points.map({ abs($0[flat] - height) }).min() else { return nil }
        let slack = nearest + simd_distance(dimensions.maximum, dimensions.minimum) * 1e-3
        let level = points.filter { abs($0[flat] - height) <= slack }
        guard let low = level.min(by: { $0[out] < $1[out] }),
            let high = level.max(by: { $0[out] < $1[out] })
        else { return nil }
        return { $0 > 0 ? high : low }
    }

    private func candidate(
        _ dimension: ModelDimensions.Linear,
        id: Int,
        choice: Choice,
        below limit: CGFloat,
        out: Int,
        flat: Int,
        height: Float,
        sign: Float,
        tier: Int,
        anchors: (SIMD3<Float>, SIMD3<Float>)
    ) -> Candidate? {
        // The least this place could score: nothing below adds less than nothing.
        let bonus = previous[id] == choice ? Self.loyalty : 0
        guard CGFloat(tier) * 12 - bonus < limit else { return nil }
        let axis = dimension.axis
        let edge = sign > 0 ? dimensions.maximum[out] : dimensions.minimum[out]
        func point(_ along: Float, _ away: Float) -> SIMD3<Float> {
            var point = SIMD3<Float>()
            point[axis] = along
            point[out] = away
            point[flat] = height
            return point
        }
        let middle = (dimension.from + dimension.to) / 2
        let step = max(simd_distance(dimensions.maximum, dimensions.minimum) * 0.05, 1e-3)
        guard let base = project(point(middle, edge)),
            let outward = project(point(middle, edge + sign * step)),
            let along = project(point(middle + step, edge))
        else { return nil }
        let u = CGVector(dx: along.x - base.x, dy: along.y - base.y)
        let v = CGVector(dx: outward.x - base.x, dy: outward.y - base.y)
        let lengths = hypot(u.dx, u.dy) * hypot(v.dx, v.dy)
        guard lengths > 0 else { return nil }
        // Too foreshortened to read: the extension lines would lie along the dimension line.
        let sine = abs(u.dx * v.dy - u.dy * v.dx) / lengths
        let reach = hypot(v.dx, v.dy)
        guard sine > 0.45, reach > hypot(u.dx, u.dy) * 0.3 else { return nil }
        let perUnit = Float(reach * sine) / step
        let away = edge + sign * (Self.firstGap + Self.nextGap * Float(tier)) / perUnit

        var from = anchors.0
        var to = anchors.1
        from[axis] = dimension.from
        to[axis] = dimension.to
        from[flat] = height
        to[flat] = height
        // An extension line may leave from beside its feature only if it does not look it.
        for (anchor, origin) in [(anchors.0, from), (anchors.1, to)] {
            var real = anchor
            real[axis] = origin[axis]
            guard let a = project(real), let b = project(origin), distance(a, b) < 8 else { return nil }
        }
        guard let a = project(point(dimension.from, away)), let b = project(point(dimension.to, away)),
            let p = project(from), let q = project(to)
        else { return nil }
        // Both ends of what is measured have to be on screen.
        guard isInView(p), isInView(q) else { return nil }
        let length = distance(a, b)
        guard length >= Self.shortest else { return nil }
        let direction = CGVector(dx: (b.x - a.x) / length, dy: (b.y - a.y) / length)

        let text = dimension.text
        let width = Self.width(of: text)
        // How much of the line the text takes up, which depends on its slope.
        let gap = abs(direction.dx) * width + abs(direction.dy) * Self.textHeight + 4
        let center: CGPoint
        var segments: [Segment] = []
        var arrows: [(tip: CGPoint, direction: CGVector)]
        if length >= gap + Self.arrow * 2 {
            center = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            segments.append(Segment(a: a, b: offset(center, direction, -gap / 2), kind: .dimension))
            segments.append(Segment(a: offset(center, direction, gap / 2), b: b, kind: .dimension))
            arrows = [(a, CGVector(dx: -direction.dx, dy: -direction.dy)), (b, direction)]
        } else {
            // No room between: arrows outside, pointing in, and the text past one end.
            let tail = Self.arrow * 1.8
            center = offset(b, direction, tail + gap / 2)
            segments.append(Segment(a: offset(a, direction, -tail), b: a, kind: .dimension))
            segments.append(Segment(a: a, b: b, kind: .dimension))
            segments.append(Segment(a: b, b: offset(b, direction, tail), kind: .dimension))
            arrows = [(a, direction), (b, CGVector(dx: -direction.dx, dy: -direction.dy))]
        }
        var extensionLength: CGFloat = 0
        for (origin, end) in [(p, a), (q, b)] {
            let reach = distance(origin, end)
            // A long way across the model, an extension line only confuses.
            guard reach > 6, coverage.share(of: origin, end) * reach < min(size.width, size.height) * 0.45
            else { return nil }
            extensionLength += reach
            let ray = CGVector(dx: (end.x - origin.x) / reach, dy: (end.y - origin.y) / reach)
            // A visible gap at the model, and a little past the dimension line.
            segments.append(
                Segment(a: offset(origin, ray, 3), b: offset(end, ray, 5), kind: .extensionLine)
            )
        }

        let label = rect(center, width)
        guard fits(label), !covers(segments), !runsAlong(segments) else { return nil }
        let onModel =
            segments.filter { $0.kind == .dimension }
            .map { coverage.share(of: $0.a, $0.b) }.max() ?? 0
        let labelOnModel = coverage.share(of: label)
        // Inside the outline is a last resort, and not at all if mostly there.
        guard onModel < 0.6, labelOnModel < 0.5 else { return nil }
        var score = onModel * 200 + labelOnModel * 200
        score += CGFloat(crossings(segments)) * 25
        score +=
            segments.filter { $0.kind == .extensionLine }
            .reduce(0) { $0 + coverage.share(of: $1.a, $1.b) } * 30
        score += CGFloat(tier) * 12 + extensionLength * 0.1
        // Reads best below and to the sides, as on a drawing.
        score += (center.y < base.y - 4 ? 3 : 0) + (1 - sine) * 20
        score -= bonus
        // Casting rays costs the most, and can only add to the score.
        guard score < limit else { return nil }
        // Extension lines through solid material would dimension what is hidden.
        let buried = [(from, point(dimension.from, away)), (to, point(dimension.to, away))].map {
            origin,
            end in
            (1...8).filter { !isVisible(simd_mix(origin, end, SIMD3(repeating: Float($0) / 9))) }.count
        }
        guard buried.allSatisfy({ $0 <= 1 }) else { return nil }
        let visible = [anchors.0, anchors.1].filter(isVisible).count
        score += CGFloat(2 - visible) * 30 + CGFloat(buried.reduce(0, +)) * 6
        guard score < limit else { return nil }
        return Candidate(
            annotation: Annotation(
                id: id,
                choice: choice,
                text: text,
                label: center,
                lines: segments.map { ($0.a, $0.b) },
                arrows: arrows
            ),
            label: label,
            segments: segments,
            score: score
        )
    }

    // MARK: - Diameters and radii

    private mutating func place(_ round: ModelDimensions.Round, id: Int) -> Annotation? {
        var best: Candidate?
        let text = round.text
        let width = Self.width(of: text)
        for (number, circle) in round.circles.prefix(12).enumerated() {
            let toward = camera.isOrthographic ? camera.back : simd_normalize(camera.eye - circle.center)
            // Nearly edge on, a circle does not look like one.
            let facing = abs(simd_dot(circle.normal, toward))
            guard facing > 0.3, let middle = project(circle.center) else { continue }
            let step = max(1, circle.points.count / 24)
            for index in stride(from: 0, to: circle.points.count, by: step) {
                let point = circle.points[index]
                guard let tip = project(point), isInView(tip), isVisible(point) else { continue }
                let radius = distance(middle, tip)
                guard radius > 4 else { continue }
                // Along the radius, as a leader to a circle should be.
                let ray = CGVector(dx: (tip.x - middle.x) / radius, dy: (tip.y - middle.y) / radius)
                // Level and upright leaders read as part of the model.
                let slant = min(abs(ray.dx), abs(ray.dy))
                guard slant > 0.25 else { continue }
                for (length, reach) in ([26, 44, 68, 98, 136] as [CGFloat]).enumerated() {
                    let elbow = offset(tip, ray, reach)
                    let side: CGFloat = ray.dx < 0 ? -1 : 1
                    let shoulder = CGPoint(x: elbow.x + side * 8, y: elbow.y)
                    let center = CGPoint(x: shoulder.x + side * (width / 2 + 2), y: shoulder.y)
                    let label = rect(center, width)
                    let segments = [
                        Segment(a: tip, b: elbow, kind: .leader),
                        Segment(a: elbow, b: shoulder, kind: .leader),
                    ]
                    guard fits(label), !covers(segments), !runsAlong(segments) else { continue }
                    var score = coverage.share(of: label) * 150 + CGFloat(crossings(segments)) * 30
                    score += coverage.share(of: tip, elbow) * 20 + reach * 0.2
                    score += CGFloat(1 - facing) * 30 + (0.71 - slant) * 15
                    let choice = Choice(first: number, second: index, third: length, fourth: 0)
                    if previous[id] == choice { score -= Self.loyalty }
                    if score < best?.score ?? .infinity {
                        best = Candidate(
                            annotation: Annotation(
                                id: id,
                                choice: choice,
                                text: text,
                                label: center,
                                lines: segments.map { ($0.a, $0.b) },
                                arrows: [(tip, CGVector(dx: -ray.dx, dy: -ray.dy))]
                            ),
                            label: label,
                            segments: segments,
                            score: score
                        )
                    }
                }
            }
        }
        return take(best)
    }

    // MARK: - Crowding

    private mutating func take(_ candidate: Candidate?) -> Annotation? {
        guard let candidate else { return nil }
        labels.append(candidate.label)
        drawn += candidate.segments
        return candidate.annotation
    }

    private static func width(of text: String) -> CGFloat {
        CGFloat(text.count) * fontSize * 0.62 + 4
    }

    private func rect(_ center: CGPoint, _ width: CGFloat) -> CGRect {
        CGRect(
            x: center.x - width / 2,
            y: center.y - Self.textHeight / 2,
            width: width,
            height: Self.textHeight
        )
    }

    /// Inside the view, clear of other text and of the lines already there.
    private func fits(_ label: CGRect) -> Bool {
        CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2).contains(label)
            && !labels.contains { $0.insetBy(dx: -4, dy: -3).intersects(label) }
            && !drawn.contains { touches($0.a, $0.b, label) }
    }

    /// Whether new lines would strike through text already there.
    private func covers(_ segments: [Segment]) -> Bool {
        segments.contains { segment in labels.contains { touches(segment.a, segment.b, $0) } }
    }

    private func touches(_ a: CGPoint, _ b: CGPoint, _ rect: CGRect) -> Bool {
        // Liang and Barsky: the part of the line inside the box, if any.
        var (low, high): (CGFloat, CGFloat) = (0, 1)
        let d = CGVector(dx: b.x - a.x, dy: b.y - a.y)
        for (p, q) in [
            (-d.dx, a.x - rect.minX), (d.dx, rect.maxX - a.x),
            (-d.dy, a.y - rect.minY), (d.dy, rect.maxY - a.y),
        ] {
            if p == 0 {
                if q < 0 { return false }
            } else if p < 0 {
                low = max(low, q / p)
            } else {
                high = min(high, q / p)
            }
        }
        return low < high
    }

    /// Whether new lines would lie along lines already there, reading as one line, or
    /// a dimension line would crowd another beside it. Extension lines may share a
    /// line, as those from one datum do.
    private func runsAlong(_ segments: [Segment]) -> Bool {
        segments.contains { segment in
            let length = distance(segment.a, segment.b)
            guard length > 1 else { return false }
            let u = CGVector(
                dx: (segment.b.x - segment.a.x) / length,
                dy: (segment.b.y - segment.a.y) / length
            )
            func place(_ point: CGPoint) -> (along: CGFloat, off: CGFloat) {
                let d = CGVector(dx: point.x - segment.a.x, dy: point.y - segment.a.y)
                return (d.dx * u.dx + d.dy * u.dy, d.dy * u.dx - d.dx * u.dy)
            }
            return drawn.contains { other in
                if segment.kind == .extensionLine, other.kind == .extensionLine { return false }
                let otherLength = distance(other.a, other.b)
                guard otherLength > 1 else { return false }
                let (a, b) = (place(other.a), place(other.b))
                // The sine of the angle between them: only near parallel lines matter.
                guard abs(b.off - a.off) < otherLength * 0.17 else { return false }
                let low = max(0, min(a.along, b.along))
                let high = min(length, max(a.along, b.along))
                let isPair = segment.kind == .dimension && other.kind == .dimension
                // End to end also reads as one line, except along a chain of dimensions.
                guard high - low > (isPair ? 2 : -10) else { return false }
                // How far apart they are where they pass each other.
                let t = b.along == a.along ? 0 : ((low + high) / 2 - a.along) / (b.along - a.along)
                return abs(a.off + (b.off - a.off) * t) < (isPair ? 12 : 7)
            }
        }
    }

    private func crossings(_ segments: [Segment]) -> Int {
        func side(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGFloat {
            (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        }
        var count = 0
        for new in segments {
            // Extension lines may cross each other freely.
            for old in drawn where new.kind != .extensionLine || old.kind != .extensionLine {
                if side(new.a, new.b, old.a) * side(new.a, new.b, old.b) < 0,
                    side(old.a, old.b, new.a) * side(old.a, old.b, new.b) < 0
                {
                    count += 1
                }
            }
        }
        return count
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(b.x - a.x, b.y - a.y)
    }

    private func offset(_ point: CGPoint, _ direction: CGVector, _ by: CGFloat) -> CGPoint {
        CGPoint(x: point.x + direction.dx * by, y: point.y + direction.dy * by)
    }

    /// Which parts of the view the model covers, in small squares.
    private struct Coverage {
        private static let cell: CGFloat = 4
        private let columns, rows: Int
        private var covered: [Bool]

        init(size: CGSize) {
            columns = Int(size.width / Self.cell) + 1
            rows = Int(size.height / Self.cell) + 1
            covered = Array(repeating: false, count: columns * rows)
        }

        /// Marks the squares whose centers are in the triangle.
        mutating func fill(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) {
            let xs = (min(a.x, b.x, c.x) / Self.cell, max(a.x, b.x, c.x) / Self.cell)
            let ys = (min(a.y, b.y, c.y) / Self.cell, max(a.y, b.y, c.y) / Self.cell)
            let left = Int(max(0, min(CGFloat(columns), (xs.0 - 0.5).rounded(.up))))
            let right = Int(max(-1, min(CGFloat(columns - 1), (xs.1 - 0.5).rounded(.down))))
            let top = Int(max(0, min(CGFloat(rows), (ys.0 - 0.5).rounded(.up))))
            let bottom = Int(max(-1, min(CGFloat(rows - 1), (ys.1 - 0.5).rounded(.down))))
            guard left <= right, top <= bottom else { return }
            func side(_ p: CGPoint, _ q: CGPoint, _ x: CGFloat, _ y: CGFloat) -> CGFloat {
                (q.x - p.x) * (y - p.y) - (q.y - p.y) * (x - p.x)
            }
            for row in top...bottom {
                let y = (CGFloat(row) + 0.5) * Self.cell
                for column in left...right {
                    let x = (CGFloat(column) + 0.5) * Self.cell
                    let (u, v, w) = (side(a, b, x, y), side(b, c, x, y), side(c, a, x, y))
                    if (u >= 0 && v >= 0 && w >= 0) || (u <= 0 && v <= 0 && w <= 0) {
                        covered[row * columns + column] = true
                    }
                }
            }
        }

        private func contains(_ point: CGPoint) -> Bool {
            let (x, y) = (point.x / Self.cell, point.y / Self.cell)
            guard x >= 0, y >= 0, x < CGFloat(columns), y < CGFloat(rows) else { return false }
            return covered[Int(y) * columns + Int(x)]
        }

        func share(of a: CGPoint, _ b: CGPoint) -> CGFloat {
            let samples = max(2, min(200, Int(hypot(b.x - a.x, b.y - a.y) / Self.cell)))
            let hits = (0...samples).filter {
                let t = CGFloat($0) / CGFloat(samples)
                return contains(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
            return CGFloat(hits.count) / CGFloat(samples + 1)
        }

        func share(of rect: CGRect) -> CGFloat {
            var hits = 0
            var total = 0
            for y in stride(from: rect.minY, through: rect.maxY, by: Self.cell) {
                for x in stride(from: rect.minX, through: rect.maxX, by: Self.cell) {
                    total += 1
                    if contains(CGPoint(x: x, y: y)) { hits += 1 }
                }
            }
            return total == 0 ? 0 : CGFloat(hits) / CGFloat(total)
        }
    }
}
