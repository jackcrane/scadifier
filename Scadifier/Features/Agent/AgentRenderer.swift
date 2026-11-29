import AppKit
import simd

/// Draws still pictures of a model for the assistant, with the viewer's own renderer
/// and shading, and axes, sizes and labels on top. It has its own renderer, so the
/// window's view is never disturbed and need not even be showing.
///
/// Orientation, as OpenSCAD has it: Z up. Front looks along +Y from -Y, right from
/// +X, top from +Z.
final class AgentRenderer {
    struct View {
        var preset = "iso"
        var eye: SIMD3<Float>?
        var target: SIMD3<Float>?
        var isOrthographic: Bool?
        var zoom: Float = 1
        var style = "shaded_edges"
        var label: String?
        /// Words for the caption about a cut.
        var section: String?
    }

    struct Marker {
        var point: SIMD3<Float>
        var label: String
    }

    struct Overlays {
        var axes = true
        var grid = true
        var dimensions = true
    }

    struct Tile {
        var image: CGImage
        var caption: String
        var camera: String
    }

    static let longestEdge = 1568
    private static let captionHeight: CGFloat = 28

    private let renderer: SceneRenderer

    init?() {
        guard let renderer = SceneRenderer() else { return nil }
        self.renderer = renderer
    }

    /// Where the camera is for a preset, and whether it draws without perspective.
    static func camera(for view: View, minimum: SIMD3<Float>, maximum: SIMD3<Float>, aspect: Float)
        -> OrbitCamera
    {
        // Azimuth from +X and elevation, in degrees.
        let angles: [String: (Float, Float)] = [
            "iso": (-55, 28), "iso_back": (125, 28), "front": (-90, 0), "back": (90, 0),
            "left": (180, 0), "right": (0, 0), "top": (-90, 90), "bottom": (-90, -90),
        ]
        var camera = OrbitCamera()
        let (azimuth, elevation) = angles[view.preset] ?? angles["iso"]!
        camera.azimuth = azimuth * .pi / 180
        camera.elevation = elevation * .pi / 180
        camera.isOrthographic = view.isOrthographic ?? !view.preset.hasPrefix("iso")

        let center = (minimum + maximum) / 2
        let radius = max(simd_length(maximum - minimum) / 2, 0.5)
        camera.target = view.target ?? center
        if let eye = view.eye {
            let from = eye - camera.target
            let length = max(simd_length(from), 0.001)
            camera.azimuth = atan2(from.y, from.x)
            camera.elevation = asin(max(-1, min(1, from.z / length)))
            camera.isOrthographic = view.isOrthographic ?? false
        }
        let tangent = tan(OrbitCamera.fieldOfView / 2)
        if camera.isOrthographic {
            // Fit the box as seen, with a tenth to spare.
            var half = SIMD2<Float>(0.5, 0.5)
            for corner in corners(minimum, maximum) {
                let offset = corner - camera.target
                half = simd_max(
                    half,
                    SIMD2(abs(simd_dot(offset, camera.right)), abs(simd_dot(offset, camera.up)))
                )
            }
            camera.distance = max(half.y, half.x / aspect) * 1.2 / tangent
        } else {
            camera.distance = radius / sin(OrbitCamera.fieldOfView / 2) * 1.1
        }
        if let eye = view.eye, !camera.isOrthographic {
            camera.distance = max(simd_distance(eye, camera.target), 0.01)
        }
        camera.distance /= max(view.zoom, 0.01)
        return camera
    }

    private static func corners(_ low: SIMD3<Float>, _ high: SIMD3<Float>) -> [SIMD3<Float>] {
        (0..<8).map { index in
            SIMD3(
                index & 1 == 0 ? low.x : high.x,
                index & 2 == 0 ? low.y : high.y,
                index & 4 == 0 ? low.z : high.z
            )
        }
    }

    /// One picture. `framing` is what the camera fits, so before and after can match.
    func tile(
        _ mesh: Mesh,
        view: View,
        framing: (SIMD3<Float>, SIMD3<Float>),
        markers: [Marker],
        overlays: Overlays,
        side: Int
    ) -> Tile? {
        renderer.show(mesh)
        let size = CGSize(width: side, height: side)
        let camera = Self.camera(for: view, minimum: framing.0, maximum: framing.1, aspect: 1)
        let style: RenderStyle =
            switch view.style {
            case "shaded": .shaded
            case "wireframe": .wireframe
            case "xray": .xray
            default: .shadedWithEdges
            }
        guard let light = NSAppearance(named: .aqua),
            let picture = renderer.image(
                size: size,
                camera: camera,
                showsGrid: overlays.grid,
                appearance: light,
                style: style
            ),
            let context = Self.context(width: side, height: side)
        else { return nil }
        context.draw(picture, in: CGRect(origin: .zero, size: size))

        let reach = (mesh.radius + simd_distance(mesh.center, camera.target)) * 2 + 1000
        let matrix = camera.projectionMatrix(aspect: 1, reach: reach) * camera.viewMatrix
        func project(_ point: SIMD3<Float>) -> CGPoint? {
            let clip = matrix * SIMD4(point.x, point.y, point.z, 1)
            guard clip.w > 0 else { return nil }
            return CGPoint(
                x: CGFloat((clip.x / clip.w + 1) / 2) * size.width,
                y: CGFloat((clip.y / clip.w + 1) / 2) * size.height
            )
        }
        func line(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ color: NSColor, width: CGFloat = 1.5) {
            guard let from = project(a), let to = project(b) else { return }
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(width)
            context.strokeLineSegments(between: [from, to])
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        defer { NSGraphicsContext.restoreGraphicsState() }

        let extent = max(mesh.size.x, mesh.size.y, mesh.size.z, 1)
        let step = Self.niceStep(extent / 4)
        if overlays.grid {
            for number in -20...20 where number != 0 {
                let value = Float(number) * step
                guard abs(value) <= extent * 1.2 else { continue }
                for point in [SIMD3(value, 0, 0), SIMD3(0, value, 0)] {
                    if let at = project(point) {
                        Self.label(Self.format(value), at: at, size: 11, color: .darkGray)
                    }
                }
            }
        }
        if overlays.axes {
            let length = extent * 0.35
            for (axis, name, color) in [
                (SIMD3<Float>(1, 0, 0), "X", NSColor.systemRed),
                (SIMD3<Float>(0, 1, 0), "Y", NSColor.systemGreen),
                (SIMD3<Float>(0, 0, 1), "Z", NSColor.systemBlue),
            ] {
                line(.zero, axis * length, color, width: 3)
                if let at = project(axis * length * 1.12) { Self.label(name, at: at, size: 16, color: color) }
            }
        }
        if overlays.dimensions, !mesh.isEmpty {
            let (low, high) = (mesh.minimum, mesh.maximum)
            let corners = Self.corners(low, high)
            for index in 0..<8 {
                for bit in [1, 2, 4] where index & bit == 0 {
                    line(
                        corners[index],
                        corners[index | bit],
                        NSColor.systemOrange.withAlphaComponent(0.6),
                        width: 1
                    )
                }
            }
            // One edge along each axis, on the side facing the camera.
            let back = camera.back
            let near = SIMD3(
                back.x >= 0 ? high.x : low.x,
                back.y >= 0 ? high.y : low.y,
                back.z >= 0 ? high.z : low.z
            )
            for axis in 0..<3 {
                var a = near
                if axis != 2 { a.z = low.z }
                var b = a
                a[axis] = low[axis]
                b[axis] = high[axis]
                guard let from = project(a), let to = project(b), hypot(to.x - from.x, to.y - from.y) > 20
                else {
                    continue
                }
                line(a, b, .systemOrange, width: 2.5)
                Self.label(
                    "\(["X", "Y", "Z"][axis]) \(String(format: "%.1f", mesh.size[axis]))",
                    at: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2),
                    size: 15,
                    color: .black,
                    boxed: true
                )
            }
        }
        for (number, marker) in markers.enumerated() {
            guard let at = project(marker.point) else { continue }
            let color = NSColor.systemPurple
            context.setFillColor(color.cgColor)
            context.fillEllipse(in: CGRect(x: at.x - 5, y: at.y - 5, width: 10, height: 10))
            let end = CGPoint(x: at.x + 28, y: at.y + 24 + CGFloat(number % 3) * 18)
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(1)
            context.strokeLineSegments(between: [at, end])
            Self.label(
                marker.label.isEmpty ? "\(number + 1)" : marker.label,
                at: end,
                size: 13,
                color: color,
                boxed: true
            )
        }
        var perMillimeter: Float?
        if camera.isOrthographic {
            let scale = Float(side) / (2 * camera.distance * tan(OrbitCamera.fieldOfView / 2))
            perMillimeter = scale
            let length = Self.niceStep(Float(side) / 5 / scale)
            let width = CGFloat(length * scale)
            context.setFillColor(NSColor.black.cgColor)
            context.fill(CGRect(x: 16, y: 18, width: width, height: 4))
            Self.label(
                "\(Self.format(length)) mm",
                at: CGPoint(x: 16 + width / 2, y: 34),
                size: 12,
                color: .black
            )
        }

        var caption = view.label ?? view.preset
        if let section = view.section { caption += " · \(section)" }
        caption += camera.isOrthographic ? " · orthographic" : " · perspective"
        if let perMillimeter { caption += String(format: " · %.2f px/mm", perMillimeter) }
        guard let image = context.makeImage() else { return nil }
        let eye = camera.eye
        let description = String(
            format: "%@: eye [%.1f, %.1f, %.1f] target [%.1f, %.1f, %.1f]",
            caption,
            eye.x,
            eye.y,
            eye.z,
            camera.target.x,
            camera.target.y,
            camera.target.z
        )
        return Tile(image: image, caption: caption, camera: description)
    }

    /// Tiles in a grid, each under its caption, as one PNG.
    static func composite(_ tiles: [Tile], columns: Int? = nil) -> Data? {
        guard let first = tiles.first else { return nil }
        let columns = columns ?? (tiles.count == 1 ? 1 : tiles.count <= 4 ? 2 : 3)
        let rows = (tiles.count + columns - 1) / columns
        let tile = CGSize(width: first.image.width, height: first.image.height)
        let full = CGSize(
            width: tile.width * CGFloat(columns),
            height: (tile.height + captionHeight) * CGFloat(rows)
        )
        let scale = min(1, CGFloat(longestEdge) / max(full.width, full.height))
        guard let context = context(width: Int(full.width * scale), height: Int(full.height * scale)) else {
            return nil
        }
        context.scaleBy(x: scale, y: scale)
        context.interpolationQuality = .high
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: full))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        for (index, item) in tiles.enumerated() {
            let x = CGFloat(index % columns) * tile.width
            let top = full.height - CGFloat(index / columns) * (tile.height + captionHeight)
            context.draw(
                item.image,
                in: CGRect(x: x, y: top - captionHeight - tile.height, width: tile.width, height: tile.height)
            )
            context.setFillColor(CGColor(gray: 0.15, alpha: 1))
            context.fill(CGRect(x: x, y: top - captionHeight, width: tile.width, height: captionHeight))
            label(
                item.caption,
                at: CGPoint(x: x + tile.width / 2, y: top - captionHeight / 2),
                size: 14,
                color: .white
            )
            context.setStrokeColor(CGColor(gray: 0.5, alpha: 1))
            context.stroke(
                CGRect(x: x, y: top - captionHeight - tile.height, width: tile.width, height: tile.height)
            )
        }
        return context.makeImage().flatMap(png)
    }

    static func png(_ image: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    /// A picture the user attached, made small enough to send.
    static func attachment(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source,
                0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: longestEdge,
                ] as CFDictionary
            )
        else { return nil }
        return png(image)
    }

    private static func context(width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }

    private static func label(
        _ text: String,
        at point: CGPoint,
        size: CGFloat,
        color: NSColor,
        boxed: Bool = false
    ) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold),
            .foregroundColor: color,
        ]
        let measured = (text as NSString).size(withAttributes: attributes)
        let origin = CGPoint(x: point.x - measured.width / 2, y: point.y - measured.height / 2)
        if boxed {
            NSColor.white.withAlphaComponent(0.85).setFill()
            NSBezierPath(rect: CGRect(origin: origin, size: measured).insetBy(dx: -3, dy: -1)).fill()
        }
        (text as NSString).draw(at: origin, withAttributes: attributes)
    }

    /// 1, 2 or 5 times a power of ten, near `value`.
    static func niceStep(_ value: Float) -> Float {
        let power = pow(10, floor(log10(max(value, 0.001))))
        let scaled = value / power
        return power * (scaled < 1.5 ? 1 : scaled < 3.5 ? 2 : scaled < 7.5 ? 5 : 10)
    }

    private static func format(_ value: Float) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%g", value)
    }
}
