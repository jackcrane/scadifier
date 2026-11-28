import AppKit
import simd

/// Renders the documentation's example shapes into still images, once each.
@Observable
final class SymbolPreviews {
    static let shared = SymbolPreviews()
    /// In points.
    static let size = CGSize(width: 140, height: 120)

    private struct Key: Hashable {
        var source: String
        var isDark: Bool
    }

    private var images: [Key: CGImage] = [:]
    @ObservationIgnored private var models: [String: RenderedModel] = [:]
    @ObservationIgnored private var renderers: [Bool: SceneRenderer] = [:]

    func image(for source: String, isDark: Bool) -> CGImage? {
        images[Key(source: source, isDark: isDark)]
    }

    func load(_ source: String, isDark: Bool) async {
        let key = Key(source: source, isDark: isDark)
        guard images[key] == nil else { return }
        if models[source] == nil {
            guard let backend = CompilerAccess.backend() else { return }
            models[source] = try? await backend.render(source: source, directory: nil)
        }
        guard let model = models[source] else { return }
        images[key] = draw(model, isDark: isDark)
    }

    /// `internal` so tests can look at every example.
    func draw(_ model: RenderedModel, isDark: Bool) -> CGImage? {
        // The popup's own background, so the picture sits in it without a frame.
        var theme = ViewerTheme.scadifier
        theme.background = EditorTheme.scadifier.popupBackground
        guard let renderer = renderers[isDark] ?? SceneRenderer(theme: theme),
            let appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        else { return nil }
        renderers[isDark] = renderer
        renderer.show(model.mesh)

        // Frame the ghosts too, not just the model.
        let points = (model.mesh.vertices + model.mesh.overlay).map(\.position)
        guard let first = points.first else { return nil }
        let low = points.reduce(first, simd_min)
        let high = points.reduce(first, simd_max)
        let center = (low + high) / 2

        var camera = OrbitCamera()
        if model.isFlat { camera.look(.top) }
        // Fit what is really there as seen from here, which is tighter than a sphere.
        let aspect = Float(Self.size.width / Self.size.height)
        camera.target = center
        let tangent = tan(OrbitCamera.fieldOfView / 2)
        camera.distance =
            points.reduce(1) { needed, point in
                let offset = point - center
                let side = abs(simd_dot(offset, camera.right)) / (tangent * aspect)
                let height = abs(simd_dot(offset, camera.up)) / tangent
                return max(needed, max(side, height) + simd_dot(offset, camera.back))
            } * 1.08

        let pixels = CGSize(width: Self.size.width * 2, height: Self.size.height * 2)
        return renderer.image(size: pixels, camera: camera, showsGrid: false, appearance: appearance)
    }
}
