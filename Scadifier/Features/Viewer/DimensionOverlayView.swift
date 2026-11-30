import AppKit

/// Draws dimensions over the 3D view. Clicks pass through to the view beneath.
///
/// They are laid out in the background, one layout at a time, and stay on screen
/// while the model moves, each new layout taking the place of the last.
final class DimensionOverlayView: NSView {
    private let theme: ViewerTheme
    private var annotations: [DimensionLayout.Annotation] = []
    private var dimensions: ModelDimensions?
    private var mesh = Mesh()
    private var isFlat = false
    private var camera = OrbitCamera()
    private var task: Task<Void, Never>?
    /// Set when what is shown no longer matches the view.
    private var isStale = false
    /// The corner the view's own controls take up: the row, and the column under it.
    private static let controlRow = CGSize(width: 130, height: 36)
    private static let controlColumn = CGSize(width: 36, height: 106)

    init(theme: ViewerTheme) {
        self.theme = theme
        super.init(frame: .zero)
        // Views do not clip by default, and lines would run over the editor.
        clipsToBounds = true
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
        // What is shown belongs to the old model.
        clear()
        update()
    }

    func look(through camera: OrbitCamera) {
        self.camera = camera
        update()
    }

    override var isHidden: Bool {
        didSet {
            guard isHidden != oldValue else { return }
            if isHidden { clear() }
            update()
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

    private func clear() {
        task?.cancel()
        task = nil
        annotations = []
        needsDisplay = true
    }

    /// Lays out afresh. A layout already under way is left to finish and be shown,
    /// then another follows, so dimensions keep up however fast the view changes.
    private func update() {
        isStale = true
        guard task == nil, !isHidden, !mesh.vertices.isEmpty else { return }
        task = Task { [weak self] in
            while !Task.isCancelled, let self, self.isStale {
                self.isStale = false
                await self.layOut()
            }
            // A cancelled task has already been let go of, and may have a successor.
            if !Task.isCancelled { self?.task = nil }
        }
    }

    private func layOut() async {
        let size = bounds.size
        let camera = camera
        let reserved = [Self.controlRow, Self.controlColumn].map {
            CGRect(x: size.width - $0.width, y: 0, width: $0.width, height: $0.height)
        }
        let measured: ModelDimensions
        if let dimensions {
            measured = dimensions
        } else {
            measured = await Self.measure(mesh, isFlat: isFlat)
            guard !Task.isCancelled else { return }
            dimensions = measured
        }
        let found = await Self.layOut(
            measured,
            camera: camera,
            size: size,
            reserved: reserved,
            previous: annotations
        )
        guard !Task.isCancelled else { return }
        annotations = found
        needsDisplay = true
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
        reserved: [CGRect],
        previous: [DimensionLayout.Annotation]
    ) async -> [DimensionLayout.Annotation] {
        DimensionLayout.annotations(
            for: dimensions,
            camera: camera,
            size: size,
            reserved: reserved,
            previous: previous
        )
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
