import MetalKit
import SwiftUI
import simd

/// The interactive 3D view. It draws only when something changes.
///
/// Drag turns the model, Option-drag or right-drag moves it, and scrolling on a
/// trackpad moves it too. Pinching or a mouse wheel zooms; double-click fits.
final class ModelView: MTKView, MTKViewDelegate {
    private let renderer: SceneRenderer

    var camera = OrbitCamera() {
        didSet {
            guard camera != oldValue else { return }
            needsDisplay = true
            reportHover()
        }
    }
    var showsGrid = true {
        didSet { needsDisplay = true }
    }
    var style = RenderStyle.shadedWithEdges {
        didSet { needsDisplay = true }
    }
    /// Cuts the model open. Only a model colored by thickness can be.
    var section: SectionCut? {
        didSet {
            renderer.section = section
            needsDisplay = true
            reportHover()
        }
    }
    /// Told what the pointer is over as it moves, or `nil` once it is over nothing.
    var onHover: ((Hover?) -> Void)?

    struct Hover {
        /// In points from the view's top left corner.
        var location: CGPoint
        /// The line of sight under the pointer.
        var origin, direction: SIMD3<Float>
    }

    private var pointer: NSPoint?
    /// Set until a model has been framed once, so later edits keep the view.
    private var needsFit = true
    private var dragPoint = NSPoint.zero

    var mesh: Mesh { renderer.mesh }

    init(renderer: SceneRenderer) {
        self.renderer = renderer
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 400), device: renderer.device)
        colorPixelFormat = SceneRenderer.colorFormat
        depthStencilPixelFormat = SceneRenderer.depthFormat
        sampleCount = SceneRenderer.sampleCount
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        isPaused = true
        enableSetNeedsDisplay = true
        delegate = self
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("3D preview")
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show(_ mesh: Mesh, thickness: ThicknessGrid? = nil) {
        renderer.show(mesh, thickness: thickness)
        if needsFit, !mesh.isEmpty, bounds.height > 0 {
            fit()
            needsFit = false
        }
        needsDisplay = true
    }

    func fit() {
        let aspect = Float(bounds.width / max(bounds.height, 1))
        camera.fit(
            center: mesh.isEmpty ? .zero : mesh.center,
            radius: mesh.isEmpty ? 30 : mesh.radius,
            aspect: aspect
        )
    }

    /// Looks from one of the standard directions, with the model framed.
    func look(_ preset: OrbitCamera.Preset) {
        camera.look(preset)
        fit()
    }

    func draw(in view: MTKView) {
        renderer.draw(in: view, camera: camera, showsGrid: showsGrid, style: style)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        // A model can arrive before the view has a size.
        if needsFit, !mesh.isEmpty, bounds.height > 0 {
            fit()
            needsFit = false
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self
            )
        )
    }

    override func mouseMoved(with event: NSEvent) {
        point(at: event)
    }

    override func mouseExited(with event: NSEvent) {
        pointer = nil
        reportHover()
    }

    override func mouseUp(with event: NSEvent) {
        point(at: event)
    }

    private func point(at event: NSEvent) {
        pointer = convert(event.locationInWindow, from: nil)
        reportHover()
    }

    private func reportHover() {
        guard let onHover else { return }
        guard let pointer, bounds.contains(pointer), bounds.width > 0, bounds.height > 0 else {
            onHover(nil)
            return
        }
        let across = SIMD2(
            Float(pointer.x / bounds.width) * 2 - 1,
            Float(pointer.y / bounds.height) * 2 - 1
        )
        let ray = camera.ray(
            through: across,
            aspect: Float(bounds.width / bounds.height),
            reach: mesh.radius * 4 + simd_distance(mesh.center, camera.target)
        )
        onHover(
            Hover(
                location: CGPoint(x: pointer.x, y: bounds.height - pointer.y),
                origin: ray.origin,
                direction: ray.direction
            )
        )
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        dragPoint = event.locationInWindow
        // Nothing is read out while dragging.
        pointer = nil
        reportHover()
        if event.clickCount == 2 { fit() }
    }

    override func rightMouseDown(with event: NSEvent) {
        dragPoint = event.locationInWindow
    }

    override func otherMouseDown(with event: NSEvent) {
        dragPoint = event.locationInWindow
    }

    override func mouseDragged(with event: NSEvent) {
        let moved = movement(to: event.locationInWindow)
        if event.modifierFlags.contains(.option) {
            pan(x: moved.width, y: moved.height)
        } else {
            // About half a turn across a typical pane.
            camera.orbit(
                horizontal: Float(-moved.width) * 0.008,
                vertical: Float(moved.height) * 0.008
            )
        }
    }

    override func rightMouseDragged(with event: NSEvent) {
        let moved = movement(to: event.locationInWindow)
        pan(x: moved.width, y: moved.height)
    }

    override func otherMouseDragged(with event: NSEvent) {
        rightMouseDragged(with: event)
    }

    /// How far the pointer went since last asked, with y growing downward.
    private func movement(to point: NSPoint) -> CGSize {
        defer { dragPoint = point }
        return CGSize(width: point.x - dragPoint.x, height: dragPoint.y - point.y)
    }

    override func scrollWheel(with event: NSEvent) {
        if event.hasPreciseScrollingDeltas, !event.modifierFlags.contains(.command) {
            pan(x: event.scrollingDeltaX, y: event.scrollingDeltaY)
        } else {
            let scale = event.hasPreciseScrollingDeltas ? 0.005 : 0.08
            camera.zoom(by: Float(exp(-event.scrollingDeltaY * scale)))
        }
    }

    override func magnify(with event: NSEvent) {
        camera.zoom(by: Float(1 / max(0.1, 1 + event.magnification)))
    }

    /// `x` and `y` are in points, with y growing downward as events report it.
    private func pan(x: CGFloat, y: CGFloat) {
        camera.pan(x: Float(x), y: Float(y), viewHeight: Float(bounds.height))
    }
}

/// Puts the viewer's `ModelView` into SwiftUI.
struct ModelViewHost: NSViewRepresentable {
    let view: ModelView

    func makeNSView(context: Context) -> ModelView { view }
    func updateNSView(_ view: ModelView, context: Context) {}
}
