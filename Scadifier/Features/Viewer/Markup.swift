import AppKit
import simd

/// One line drawn on the 3D view. Its points are measured from the view's middle in
/// units of its height, up being positive, so they stay on the model if the pane
/// is resized.
nonisolated struct MarkupStroke: Equatable, Sendable {
    var points: [SIMD2<Float>]

    static func point(_ location: CGPoint, in size: CGSize) -> SIMD2<Float> {
        let height = max(size.height, 1)
        return SIMD2(
            Float((location.x - size.width / 2) / height),
            Float((location.y - size.height / 2) / height)
        )
    }

    func location(_ point: SIMD2<Float>, in size: CGSize) -> CGPoint {
        CGPoint(
            x: CGFloat(point.x) * size.height + size.width / 2,
            y: CGFloat(point.y) * size.height + size.height / 2
        )
    }

    /// Whether it comes back to where it began, as a circle drawn around something does.
    var isLoop: Bool {
        guard points.count > 8, let first = points.first, let last = points.last else { return false }
        let low = points.reduce(first) { simd_min($0, $1) }
        let high = points.reduce(first) { simd_max($0, $1) }
        return simd_distance(first, last) < simd_length(high - low) * 0.25
    }
}

/// What the user marked: a picture of their view and, in words, where on the model
/// the marks fall.
nonisolated struct MarkupCapture: Equatable, Sendable {
    var image: Data
    var note: String
}

enum Markup {
    static let color = NSColor.systemRed

    static func draw(_ strokes: [MarkupStroke], in size: CGSize, width: CGFloat) {
        for stroke in strokes {
            let path = NSBezierPath()
            path.lineWidth = width
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            for (index, point) in stroke.points.enumerated() {
                let location = stroke.location(point, in: size)
                if index == 0 {
                    path.move(to: location)
                    // A click alone still leaves a dot.
                    path.line(to: location)
                } else {
                    path.line(to: location)
                }
            }
            color.setStroke()
            path.stroke()
        }
    }

    /// Where on the model each stroke falls, found by looking along it.
    static func describe(_ strokes: [MarkupStroke], on mesh: Mesh, camera: OrbitCamera, aspect: Float)
        -> String
    {
        let vertices = mesh.vertices
        let tree = TriangleTree(
            stride(from: 0, to: vertices.count - 2, by: 3).map {
                Triangle(a: vertices[$0].position, b: vertices[$0 + 1].position, c: vertices[$0 + 2].position)
            }
        )
        let reach = mesh.radius * 4 + simd_distance(mesh.center, camera.target)

        func hit(_ point: SIMD2<Float>) -> (point: SIMD3<Float>, normal: SIMD3<Float>)? {
            let across = SIMD2(point.x * 2 / max(aspect, 0.01), point.y * 2)
            let ray = camera.ray(through: across, aspect: aspect, reach: reach)
            return tree.nearestCrossing(
                from: ray.origin,
                along: ray.direction,
                within: .greatestFiniteMagnitude
            )
            .map { (ray.origin + ray.direction * $0.distance, $0.normal) }
        }
        func text(_ v: SIMD3<Float>) -> String { String(format: "[%.1f, %.1f, %.1f]", v.x, v.y, v.z) }

        var lines = [
            "The user drew on the 3D view. The picture shows their view of the model with the strokes in red.",
            "Camera eye \(text(camera.eye)), looking at \(text(camera.target)).",
        ]
        for (number, stroke) in strokes.prefix(12).enumerated() {
            let step = max(stroke.points.count / 80, 1)
            let hits = stride(from: 0, to: stroke.points.count, by: step).compactMap {
                hit(stroke.points[$0])
            }
            var line = "Stroke \(number + 1)\(stroke.isLoop ? " (a loop)" : ""): "
            if let first = hits.first {
                let low = hits.reduce(first.point) { simd_min($0, $1.point) }
                let high = hits.reduce(first.point) { simd_max($0, $1.point) }
                line += "lies on surfaces within \(text(low)) to \(text(high))."
            } else {
                line += "does not cross the model."
            }
            if stroke.isLoop {
                let middle = stroke.points.reduce(SIMD2<Float>.zero, +) / Float(stroke.points.count)
                if let inside = hit(middle) {
                    line +=
                        " The middle of the loop is at \(text(inside.point)) on a face pointing \(text(inside.normal))."
                }
            }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    /// The view as the user sees it, with the strokes on it.
    static func capture(
        _ strokes: [MarkupStroke],
        mesh: Mesh,
        camera: OrbitCamera,
        size: CGSize,
        style: RenderStyle
    ) -> MarkupCapture? {
        guard !strokes.isEmpty, size.width >= 1, size.height >= 1, let renderer = SceneRenderer(),
            let light = NSAppearance(named: .aqua)
        else { return nil }
        renderer.show(mesh)
        let scale = min(2, CGFloat(AgentRenderer.longestEdge) / max(size.width, size.height))
        let pixels = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        guard
            let picture = renderer.image(
                size: pixels,
                camera: camera,
                showsGrid: true,
                appearance: light,
                style: style
            ),
            let context = CGContext(
                data: nil,
                width: Int(pixels.width),
                height: Int(pixels.height),
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        context.draw(picture, in: CGRect(origin: .zero, size: pixels))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        draw(strokes, in: pixels, width: 4 * scale)
        NSGraphicsContext.restoreGraphicsState()
        guard let image = context.makeImage(), let data = AgentRenderer.png(image) else { return nil }
        let aspect = Float(size.width / size.height)
        return MarkupCapture(image: data, note: describe(strokes, on: mesh, camera: camera, aspect: aspect))
    }
}

/// Shows the strokes over the 3D view. The view beneath takes the mouse.
final class MarkupOverlayView: NSView {
    var strokes: [MarkupStroke] = [] {
        didSet { needsDisplay = true }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        Markup.draw(strokes, in: bounds.size, width: 3)
    }
}
