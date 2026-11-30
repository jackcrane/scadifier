import Foundation

enum RenderState: Equatable {
    case noCompiler
    /// The text changed and automatic rendering is off.
    case outdated
    case waiting
    case rendering
    case finished
    case failed(String)
}

/// Turns the editor's text into the model on screen. Renders run in the background;
/// an edit cancels the one in flight, and the last good model stays until a new one
/// is ready.
@Observable
final class ViewerModel {
    private(set) var state = RenderState.noCompiler
    private(set) var model = RenderedModel()

    /// Created on first use; `nil` on a Mac without Metal.
    @ObservationIgnored private(set) lazy var view: ModelView? = SceneRenderer().map {
        let view = ModelView(renderer: $0)
        view.style = style
        view.onMarkupChange = { [weak self] in self?.hasMarkup = $0 }
        return view
    }

    /// Remembered, so new windows start with the style last chosen.
    var style: RenderStyle {
        didSet {
            view?.style = style
            defaults.set(style.rawValue, forKey: PreferenceKey.renderStyle)
        }
    }

    /// The pen tool: draw on the model, with the camera held still.
    var isMarkingUp = false {
        didSet { view?.isMarkingUp = isMarkingUp }
    }
    private(set) var hasMarkup = false
    /// Whether the assistant is waiting for something to be drawn, and how to send it.
    @ObservationIgnored var isMarkupRequested: () -> Bool = { false }
    @ObservationIgnored var sendRequestedMarkup: () -> Void = {}

    /// Puts the pen away. If the drawing was asked for, it goes at once.
    func finishMarkup() {
        if isMarkupRequested(), hasMarkup { sendRequestedMarkup() }
        isMarkingUp = false
    }

    func clearMarkup() {
        view?.clearMarkup()
    }

    func captureMarkup() -> MarkupCapture? {
        view?.captureMarkup()
    }

    var showsGrid = true {
        didSet { view?.showsGrid = showsGrid }
    }
    var showsDimensions = false {
        didSet { view?.showsDimensions = showsDimensions }
    }
    var isOrthographic = false {
        didSet { view?.prefersOrthographic = isOrthographic }
    }
    var rendersAutomatically = true {
        didSet {
            if rendersAutomatically, !oldValue, state == .outdated { render() }
        }
    }

    @ObservationIgnored var backend: (any ModelBackend)? {
        didSet {
            renderedSource = nil
            if backend == nil {
                task?.cancel()
                state = .noCompiler
            } else {
                render()
            }
        }
    }
    /// Where relative paths in the program start; `nil` for nowhere.
    @ObservationIgnored var directory: URL? {
        didSet { if directory != oldValue { invalidate() } }
    }
    /// Reads the current text. Asked only when a render starts.
    @ObservationIgnored var source: () -> String = { "" }
    /// Marks up the text on its way to the renderer.
    @ObservationIgnored var highlight: (String) -> String = { $0 }
    @ObservationIgnored var debounce: Duration = .milliseconds(500)

    @ObservationIgnored private var task: Task<Void, Never>?
    /// The next model shown is to be framed.
    @ObservationIgnored private var fitsNextRender = false
    /// The text behind `model`, so unchanged text is not rendered twice.
    @ObservationIgnored private var renderedSource: String?

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        style =
            defaults.string(forKey: PreferenceKey.renderStyle).flatMap(RenderStyle.init) ?? .shadedWithEdges
    }

    func sourceChanged() {
        guard backend != nil else { return }
        task?.cancel()
        guard rendersAutomatically else {
            state = .outdated
            return
        }
        if state != .waiting { state = .waiting }
        start(after: debounce)
    }

    /// The text may be the same, but what it reads is not.
    func invalidate() {
        renderedSource = nil
        sourceChanged()
    }

    /// Renders now, even if nothing changed.
    func render() {
        guard backend != nil else { return }
        task?.cancel()
        renderedSource = nil
        state = .waiting
        start(after: .zero)
    }

    private func start(after delay: Duration) {
        let directory = directory
        task = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, let backend = self.backend else { return }
            let source = self.highlight(self.source())
            if source == self.renderedSource {
                self.state = .finished
                return
            }
            self.state = .rendering
            do {
                let model = try await backend.render(source: source, directory: directory)
                guard !Task.isCancelled else { return }
                self.renderedSource = source
                self.model = model
                self.view?.show(model.mesh, isFlat: model.isFlat)
                if self.fitsNextRender, !model.mesh.isEmpty {
                    self.fitsNextRender = false
                    self.view?.fit()
                }
                self.state = .finished
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                self.renderedSource = nil
                self.state = .failed(error.localizedDescription)
            }
        }
    }

    /// Zooms to fit whatever the next render that builds something shows.
    func fitNextRender() {
        fitsNextRender = true
    }

    func zoomToFit() {
        view?.fit()
    }

    func look(_ preset: OrbitCamera.Preset) {
        view?.look(preset)
    }
}
