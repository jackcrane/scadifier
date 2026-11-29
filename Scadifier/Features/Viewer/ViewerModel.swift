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
        return view
    }

    /// Remembered, so new windows start with the style last chosen.
    var style: RenderStyle {
        didSet {
            view?.style = style
            defaults.set(style.rawValue, forKey: PreferenceKey.renderStyle)
        }
    }

    var showsGrid = true {
        didSet { view?.showsGrid = showsGrid }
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
    /// Reads the current text. Asked only when a render starts.
    @ObservationIgnored var source: () -> String = { "" }
    /// Marks up the text on its way to the renderer.
    @ObservationIgnored var highlight: (String) -> String = { $0 }
    @ObservationIgnored var debounce: Duration = .milliseconds(500)

    @ObservationIgnored private var task: Task<Void, Never>?
    /// The text behind `model`, so unchanged text is not rendered twice.
    @ObservationIgnored private var renderedSource: String?
    /// The text of the latest render to start.
    @ObservationIgnored private var renderingSource: String?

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

    /// The text is the same, but what to highlight in it may not be.
    func highlightChanged() {
        guard backend != nil, rendersAutomatically else { return }
        // Many lines have nothing to highlight: moving among them changes nothing.
        let next = highlight(source())
        if state == .finished, next == renderedSource { return }
        if state == .rendering, next == renderingSource { return }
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
        task = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, let backend = self.backend else { return }
            let source = self.highlight(self.source())
            if source == self.renderedSource {
                self.state = .finished
                return
            }
            self.state = .rendering
            self.renderingSource = source
            do {
                let model = try await backend.render(source: source, directory: nil)
                guard !Task.isCancelled else { return }
                self.renderedSource = source
                self.model = model
                self.view?.show(model.mesh)
                self.state = .finished
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                self.renderedSource = nil
                self.state = .failed(error.localizedDescription)
            }
        }
    }

    func zoomToFit() {
        view?.fit()
    }

    func look(_ preset: OrbitCamera.Preset) {
        view?.look(preset)
    }
}
