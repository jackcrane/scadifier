import AppKit

/// Draws dimensions over the 3D view. Clicks pass through to the view beneath.
///
/// They are laid out in the background once the view holds still, and hidden while
/// it moves, so they do not jump about as the model turns.
final class DimensionOverlayView: NSView {
    private let theme: ViewerTheme
    private var annotations: [DimensionLayout.Annotation] = []
    private var dimensions: ModelDimensions?
    private var mesh = Mesh()
    private var isFlat = false
    private var camera = OrbitCamera()
    private var task: Task<Void, Never>?
    private static let settleTime = Duration.milliseconds(150)
    /// The corner the view's own controls take up.
    private static let controls = CGSize(width: 130, height: 36)

    init(theme: ViewerTheme) {
        self.theme = theme
        super.init(frame: .zero)
        isHidden = true
        autoresizingMask = [.width, .height]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ mesh: Mesh, isFlat: Bool) {
        self.mesh = mesh
        self.isFlat = isFlat
        dimensions = nil
        update()
    }

    func look(through camera: OrbitCamera) {
        self.camera = camera
        update()
    }

    override var isHidden: Bool {
        didSet {
            if isHidden != oldValue { update() }
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed { update() }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    /// Clears what is drawn and lays out afresh once nothing has changed for a moment.
    private func update() {
        task?.cancel()
        if !annotations.isEmpty {
            annotations = []
            needsDisplay = true
        }
        guard !isHidden, !mesh.vertices.isEmpty else { return }
        let size = bounds.size
        let reserved = CGRect(
            x: size.width - Self.controls.width,
            y: 0,
            width: Self.controls.width,
            height: Self.controls.height
        )
        task = Task { [weak self, mesh, isFlat, camera, known = dimensions] in
            try? await Task.sleep(for: Self.settleTime)
            guard !Task.isCancelled else { return }
            let dimensions: ModelDimensions
            if let known {
                dimensions = known
            } else {
                dimensions = await Self.measure(mesh, isFlat: isFlat)
            }
            guard !Task.isCancelled else { return }
            self?.dimensions = dimensions
            let annotations = await Self.layOut(dimensions, camera: camera, size: size, reserved: reserved)
            guard !Task.isCancelled else { return }
            self?.annotations = annotations
            self?.needsDisplay = true
        }
    }

    @concurrent
    private static func measure(_ mesh: Mesh, isFlat: Bool) async -> ModelDimensions {
        ModelDimensions(mesh: mesh, isFlat: isFlat)
    }

    @concurrent
    private static func layOut(
        _ dimensions: ModelDimensions,
        camera: OrbitCamera,
        size: CGSize,
        reserved: CGRect
    ) async -> [DimensionLayout.Annotation] {
        DimensionLayout.annotations(for: dimensions, camera: camera, size: size, reserved: [reserved])
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        Self.draw(annotations, theme: theme, in: context)
    }

    /// Into a context with its origin at the top left, current in AppKit as well.
    static func draw(
        _ annotations: [DimensionLayout.Annotation],
        theme: ViewerTheme,
        in context: CGContext
    ) {
        let ink = theme.edge.nsColor
        let paper = theme.background.nsColor
        func lines(_ color: NSColor, width: CGFloat) {
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(width)
            for annotation in annotations {
                for (a, b) in annotation.lines {
                    context.move(to: a)
                    context.addLine(to: b)
                }
            }
            context.strokePath()
        }
        // An edge of the background around each line keeps it clear of the model.
        lines(paper.withAlphaComponent(0.7), width: 3)
        lines(ink, width: 0.75)

        let font = NSFont.monospacedDigitSystemFont(ofSize: DimensionLayout.fontSize, weight: .regular)
        for annotation in annotations {
            context.setFillColor(ink.cgColor)
            for (tip, direction) in annotation.arrows {
                // Three times as long as wide.
                let (length, half): (CGFloat, CGFloat) = (9, 1.5)
                let base = CGPoint(x: tip.x - direction.dx * length, y: tip.y - direction.dy * length)
                context.move(to: tip)
                context.addLine(to: CGPoint(x: base.x - direction.dy * half, y: base.y + direction.dx * half))
                context.addLine(to: CGPoint(x: base.x + direction.dy * half, y: base.y - direction.dx * half))
                context.fillPath()
            }

            // Always level, so every one reads from the bottom.
            let text = NSAttributedString(
                string: annotation.text,
                attributes: [.font: font, .foregroundColor: ink]
            )
            let size = text.size()
            let box = CGRect(
                x: annotation.label.x - size.width / 2,
                y: annotation.label.y - size.height / 2,
                width: size.width,
                height: size.height
            )
            context.setFillColor(paper.withAlphaComponent(0.85).cgColor)
            context.fill(box.insetBy(dx: -1, dy: 0))
            text.draw(at: box.origin)
        }
    }
}
