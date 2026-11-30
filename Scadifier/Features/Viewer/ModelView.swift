import MetalKit
import SwiftUI
import simd

/// The interactive 3D view. It draws only when something changes.
///
/// Drag turns the model, Option-drag or right-drag moves it, and scrolling on a
/// trackpad moves it too. Pinching or a mouse wheel zooms; double-click fits.
///
/// While marking up, dragging draws and the camera holds still. What was drawn stays
/// once the pen is put away, until the view moves out from under it.
final class ModelView: MTKView, MTKViewDelegate {
    private let renderer: SceneRenderer

    var camera = OrbitCamera() {
        didSet {
            guard camera != oldValue else { return }
            // Strokes are on the screen, not the model: moving would leave them behind.
            if !isMarkingUp, !strokes.isEmpty { strokes = [] }
            needsDisplay = true
            dimensionOverlay.look(through: camera)
            reportHover()
            onCameraChange?(camera)
        }
    }
    /// Told as the camera moves, for a view that is to move with this one.
    var onCameraChange: ((OrbitCamera) -> Void)?
    /// Off for a view whose framing is decided for it.
    var fitsFirstModel = true
    /// Calls out the model's sizes over it.
    var showsDimensions: Bool {
        get { !dimensionOverlay.isHidden }
        set { dimensionOverlay.isHidden = !newValue }
    }
    private let dimensionOverlay: DimensionOverlayView
    private let markupOverlay = MarkupOverlayView()
    /// The pen tool.
    var isMarkingUp = false {
        didSet {
            guard isMarkingUp != oldValue else { return }
            flight?.cancel()
            window?.invalidateCursorRects(for: self)
        }
    }
    private(set) var strokes: [MarkupStroke] = [] {
        didSet {
            markupOverlay.strokes = strokes
            if strokes.isEmpty != oldValue.isEmpty { onMarkupChange?(!strokes.isEmpty) }
        }
    }
    /// Told when there starts or stops being something drawn.
    var onMarkupChange: ((Bool) -> Void)?
    var showsGrid = true {
        didSet { needsDisplay = true }
    }
    var style = RenderStyle.shadedWithEdges {
        didSet { needsDisplay = true }
    }
    /// The projection chosen for the view. A square view is orthographic whatever
    /// this is, until the camera is next moved by hand.
    var prefersOrthographic = false {
        didSet {
            flight?.cancel()
            camera.isOrthographic = prefersOrthographic
        }
    }
    /// The animation toward a preset view.
    private var flight: Task<Void, Never>?
    private static let flightTime = Duration.milliseconds(350)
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
        dimensionOverlay = DimensionOverlayView(theme: renderer.theme)
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 400), device: renderer.device)
        colorPixelFormat = SceneRenderer.colorFormat
        depthStencilPixelFormat = SceneRenderer.depthFormat
        sampleCount = SceneRenderer.sampleCount
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        isPaused = true
        enableSetNeedsDisplay = true
        delegate = self
        dimensionOverlay.frame = bounds
        addSubview(dimensionOverlay)
        markupOverlay.frame = bounds
        markupOverlay.autoresizingMask = [.width, .height]
        addSubview(markupOverlay)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("3D preview")
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show(_ mesh: Mesh, thickness: ThicknessGrid? = nil, isFlat: Bool = false) {
        // What was drawn was drawn on the old shape.
        if !strokes.isEmpty, mesh != renderer.mesh { strokes = [] }
        renderer.show(mesh, thickness: thickness)
        dimensionOverlay.show(mesh, isFlat: isFlat)
        if needsFit, fitsFirstModel, !mesh.isEmpty, bounds.height > 0 {
            fit()
            needsFit = false
        }
        needsDisplay = true
    }

    func clearMarkup() {
        strokes = []
    }

    func captureMarkup() -> MarkupCapture? {
        Markup.capture(strokes, mesh: mesh, camera: camera, size: bounds.size, style: style)
    }

    func fit() {
        guard !isMarkingUp else { return }
        flight?.cancel()
        fit(&camera)
    }

    /// Frames a box, which need not be what this view shows.
    func frame(minimum: SIMD3<Float>, maximum: SIMD3<Float>) {
        flight?.cancel()
        camera.fit(
            center: (minimum + maximum) / 2,
            radius: max(simd_distance(minimum, maximum) / 2, 0.001),
            // Square until the view has been given a size.
            aspect: bounds.width > 0 && bounds.height > 0 ? Float(bounds.width / bounds.height) : 1
        )
    }

    private func fit(_ camera: inout OrbitCamera) {
        let aspect = Float(bounds.width / max(bounds.height, 1))
        camera.fit(
            center: mesh.isEmpty ? .zero : mesh.center,
            radius: mesh.isEmpty ? 30 : mesh.radius,
            aspect: aspect
        )
    }

    /// Looks from one of the standard directions, with the model framed.
    func look(_ preset: OrbitCamera.Preset) {
        guard !isMarkingUp else { return }
        var end = camera
        end.look(preset)
        end.isOrthographic = preset.isSquare || prefersOrthographic
        fit(&end)
        fly(to: end)
    }

    private func fly(to end: OrbitCamera) {
        flight?.cancel()
        // Nothing to watch off screen, and some would rather not see things move.
        guard window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            camera = end
            return
        }
        let start = camera
        let clock = ContinuousClock()
        let began = clock.now
        flight = Task { [weak self] in
            while !Task.isCancelled {
                let share = Float(min((clock.now - began) / Self.flightTime, 1))
                // Eases in and out.
                let eased = share * share * (3 - 2 * share)
                self?.camera = .between(start, end, share: eased)
                if share >= 1 { break }
                try? await Task.sleep(for: .milliseconds(8))
            }
        }
    }

    /// The camera is being moved by hand: stop any animation and go back to the
    /// chosen projection.
    private func takeOver() {
        flight?.cancel()
        camera.isOrthographic = prefersOrthographic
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
        if needsFit, fitsFirstModel, !mesh.isEmpty, bounds.height > 0 {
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

    override func resetCursorRects() {
        if isMarkingUp { addCursorRect(bounds, cursor: .crosshair) }
    }

    private func drawnPoint(_ event: NSEvent) -> SIMD2<Float> {
        MarkupStroke.point(convert(event.locationInWindow, from: nil), in: bounds.size)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if isMarkingUp {
            strokes.append(MarkupStroke(points: [drawnPoint(event)]))
            return
        }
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
        if isMarkingUp {
            if !strokes.isEmpty { strokes[strokes.count - 1].points.append(drawnPoint(event)) }
            return
        }
        takeOver()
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
        guard !isMarkingUp else { return }
        takeOver()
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
        guard !isMarkingUp else { return }
        takeOver()
        if event.hasPreciseScrollingDeltas, !event.modifierFlags.contains(.command) {
            pan(x: event.scrollingDeltaX, y: event.scrollingDeltaY)
        } else {
            let scale = event.hasPreciseScrollingDeltas ? 0.005 : 0.08
            camera.zoom(by: Float(exp(-event.scrollingDeltaY * scale)))
        }
    }

    override func magnify(with event: NSEvent) {
        guard !isMarkingUp else { return }
        takeOver()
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
