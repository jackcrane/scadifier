import AppKit
import simd

/// The shaded, edged, three-dimensional picture on a drawing, made with the viewer's
/// own renderer.
enum DrawingPicture {
    private static let size = CGSize(width: 1200, height: 1200)

    /// Seen isometrically from the front, right and above.
    static func image(of mesh: Mesh) -> CGImage? {
        guard !mesh.isEmpty, let renderer = SceneRenderer(), let light = NSAppearance(named: .aqua)
        else { return nil }
        renderer.show(mesh)
        var camera = OrbitCamera()
        camera.azimuth = -.pi / 4
        camera.elevation = atan(1 / Float(2).squareRoot())
        camera.isOrthographic = true
        camera.target = mesh.center
        var half: Float = 1e-3
        for index in 0..<8 {
            let corner = SIMD3(
                index & 1 == 0 ? mesh.minimum.x : mesh.maximum.x,
                index & 2 == 0 ? mesh.minimum.y : mesh.maximum.y,
                index & 4 == 0 ? mesh.minimum.z : mesh.maximum.z
            )
            let offset = corner - camera.target
            half = max(half, abs(simd_dot(offset, camera.right)), abs(simd_dot(offset, camera.up)))
        }
        camera.distance = half * 1.04 / tan(OrbitCamera.fieldOfView / 2)
        return renderer.image(
            size: size,
            camera: camera,
            showsGrid: false,
            appearance: light,
            style: .shadedWithEdges
        )
    }
}
