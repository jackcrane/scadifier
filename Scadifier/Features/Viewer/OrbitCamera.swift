import simd

/// A turntable camera with Z up, as OpenSCAD has it.
nonisolated struct OrbitCamera: Equatable {
    enum Preset: String, CaseIterable, Identifiable {
        case diagonal = "Diagonal"
        case top = "Top"
        case bottom = "Bottom"
        case front = "Front"
        case back = "Back"
        case left = "Left"
        case right = "Right"

        var id: Self { self }

        /// The views square to an axis are drawn without perspective.
        var isSquare: Bool { self != .diagonal }

        /// Azimuth and elevation in degrees.
        var angles: (Float, Float) {
            switch self {
            case .diagonal: (-45, 30)
            case .top: (-90, 90)
            case .bottom: (-90, -90)
            case .front: (-90, 0)
            case .back: (90, 0)
            case .left: (180, 0)
            case .right: (0, 0)
            }
        }
    }

    /// The point looked at and turned around.
    var target = SIMD3<Float>(repeating: 0)
    var distance: Float = 140
    /// Radians around Z, measured from +X to where the eye is.
    var azimuth: Float = -.pi / 4
    /// Radians above the XY plane.
    var elevation: Float = .pi / 6
    /// 0 for perspective, 1 for orthographic, and between them while changing over.
    var orthography: Float = 0

    var isOrthographic: Bool {
        get { orthography >= 0.5 }
        set { orthography = newValue ? 1 : 0 }
    }

    static let fieldOfView: Float = 30 * .pi / 180

    /// From the target toward the eye.
    var back: SIMD3<Float> {
        SIMD3(cos(elevation) * cos(azimuth), cos(elevation) * sin(azimuth), sin(elevation))
    }
    // Built from the angles, so looking straight down stays well defined.
    var right: SIMD3<Float> { SIMD3(-sin(azimuth), cos(azimuth), 0) }
    var up: SIMD3<Float> { simd_cross(back, right) }
    var eye: SIMD3<Float> { target + back * distance }

    /// The line of sight through a point of the view.
    /// - Parameters:
    ///   - point: from -1 to 1 across and up the view.
    ///   - reach: how far from the target an orthographic ray has to start.
    func ray(
        through point: SIMD2<Float>,
        aspect: Float,
        reach: Float
    ) -> (origin: SIMD3<Float>, direction: SIMD3<Float>) {
        let spread = tan(Self.fieldOfView / 2)
        let across = right * (point.x * spread * aspect) + up * (point.y * spread)
        if isOrthographic {
            return (eye + across * distance + back * reach, -back)
        }
        return (eye, simd_normalize(across - back))
    }

    mutating func orbit(horizontal: Float, vertical: Float) {
        azimuth = (azimuth + horizontal).truncatingRemainder(dividingBy: 2 * .pi)
        elevation = min(.pi / 2, max(-.pi / 2, elevation + vertical))
    }

    /// Moves the model by a distance in points, in a view `height` points tall.
    mutating func pan(x: Float, y: Float, viewHeight height: Float) {
        guard height > 0 else { return }
        let perPoint = 2 * distance * tan(Self.fieldOfView / 2) / height
        target -= right * (x * perPoint)
        target += up * (y * perPoint)
    }

    mutating func zoom(by factor: Float) {
        distance = min(1e6, max(1e-2, distance * factor))
    }

    /// The camera `share` of the way from one to another, turning the short way round.
    static func between(_ from: OrbitCamera, _ to: OrbitCamera, share: Float) -> OrbitCamera {
        guard share < 1 else { return to }
        func mix(_ a: Float, _ b: Float) -> Float { a + (b - a) * share }
        var camera = to
        camera.target = simd_mix(from.target, to.target, SIMD3(repeating: share))
        // By ratio, so zooming looks steady.
        camera.distance = from.distance * pow(to.distance / from.distance, share)
        let turn = (to.azimuth - from.azimuth).remainder(dividingBy: 2 * .pi)
        camera.azimuth = from.azimuth + turn * share
        camera.elevation = mix(from.elevation, to.elevation)
        camera.orthography = mix(from.orthography, to.orthography)
        return camera
    }

    mutating func look(_ preset: Preset) {
        let (azimuth, elevation) = preset.angles
        self.azimuth = azimuth * .pi / 180
        self.elevation = elevation * .pi / 180
    }

    /// Centers a sphere and backs off until it fills the view.
    mutating func fit(center: SIMD3<Float>, radius: Float, aspect: Float) {
        target = center
        let vertical = Self.fieldOfView / 2
        let horizontal = atan(tan(vertical) * max(aspect, 0.01))
        distance = max(radius, 0.5) / sin(min(vertical, horizontal)) * 1.05
    }

    var viewMatrix: simd_float4x4 {
        let (r, u, b, e) = (right, up, back, eye)
        return simd_float4x4(
            rows: [
                SIMD4(r.x, r.y, r.z, -simd_dot(r, e)),
                SIMD4(u.x, u.y, u.z, -simd_dot(u, e)),
                SIMD4(b.x, b.y, b.z, -simd_dot(b, e)),
                SIMD4(0, 0, 0, 1),
            ])
    }

    /// For Metal's depth range of 0 to 1.
    /// - Parameter reach: how far from the target things are still drawn.
    func projectionMatrix(aspect: Float, reach: Float) -> simd_float4x4 {
        let scale = 1 / tan(Self.fieldOfView / 2)
        let far = distance + reach
        let near = max(distance - reach, distance / 500)
        func orthographic(near: Float) -> simd_float4x4 {
            let height = distance * tan(Self.fieldOfView / 2)
            return simd_float4x4(
                rows: [
                    SIMD4(1 / (height * aspect), 0, 0, 0),
                    SIMD4(0, 1 / height, 0, 0),
                    SIMD4(0, 0, -1 / (far - near), -near / (far - near)),
                    SIMD4(0, 0, 0, 1),
                ])
        }
        let perspective = simd_float4x4(
            rows: [
                SIMD4(scale / aspect, 0, 0, 0),
                SIMD4(0, scale, 0, 0),
                SIMD4(0, 0, -far / (far - near), -far * near / (far - near)),
                SIMD4(0, 0, -1, 0),
            ])
        // Orthographic may start behind the eye, which is fine there.
        if orthography >= 1 { return orthographic(near: distance - reach) }
        if orthography <= 0 { return perspective }
        // Part way: scaled to agree at the target, which so holds its size while the
        // rest eases from one to the other.
        return perspective * (1 / distance) * (1 - orthography)
            + orthographic(near: near) * orthography
    }
}
