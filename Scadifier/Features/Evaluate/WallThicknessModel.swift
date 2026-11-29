import Foundation

/// One wall thickness analysis: renders the program, measures it and shows the result.
@Observable
final class WallThicknessModel {
    enum State {
        case rendering
        /// Getting the rendered model ready to be measured.
        case preparing
        /// How much is done, from 0 to 1.
        case measuring(Double)
        case finished(ThicknessGrid)
        case failed(String)
    }

    /// The thickness under the pointer; `nil` there means too thin to measure.
    struct Readout: Equatable {
        var location: CGPoint
        var thickness: Float?
    }

    private(set) var state = State.rendering
    private(set) var readout: Readout?

    var isSectioned = false {
        didSet { showCut() }
    }
    var cut = SectionCut() {
        didSet { showCut() }
    }

    /// Created on first use; `nil` on a Mac without Metal.
    @ObservationIgnored private(set) lazy var view: ModelView? = SceneRenderer().map {
        let view = ModelView(renderer: $0)
        view.style = .shaded
        view.onHover = { [weak self] in self?.hovered($0) }
        return view
    }

    var grid: ThicknessGrid? {
        if case .finished(let grid) = state { return grid }
        return nil
    }

    /// How far the cut can go along its axis: just inside the model.
    var cutRange: ClosedRange<Float> {
        guard let grid else { return 0...1 }
        let axis = cut.axis.rawValue
        let (low, high) = (grid.minimum[axis], grid.maximum[axis])
        let inset = (high - low) * 0.001
        return (low + inset)...max(high - inset, low + inset)
    }

    /// Cuts across `axis`, starting half way through.
    func cut(along axis: SectionCut.Axis) {
        var next = cut
        next.axis = axis
        if let grid {
            next.position = (grid.minimum[axis.rawValue] + grid.maximum[axis.rawValue]) / 2
        }
        cut = next
    }

    func run(source: String, backend: (any ModelBackend)? = CompilerAccess.backend()) async {
        // The window's task starts again if its view comes back.
        guard grid == nil else { return }
        guard let backend else {
            state = .failed(String(localized: "No compiler. Choose one in Settings."))
            return
        }
        do {
            state = .rendering
            let model = try await backend.render(source: source, directory: nil)
            if model.isFlat {
                state = .failed(String(localized: "2D shapes have no wall thickness."))
                return
            }
            state = .preparing
            let grid = try await ThicknessGrid.measure(model.mesh) { [weak self] done in
                await self?.measured(done)
            }
            guard !grid.cells.isEmpty else {
                state = .failed(
                    model.mesh.vertices.isEmpty
                        ? String(localized: "The program builds nothing to measure.")
                        : String(localized: "No cube landed inside the model. Its walls are too thin.")
                )
                return
            }
            state = .finished(grid)
            cut(along: cut.axis)
            view?.show(model.mesh, thickness: grid)
        } catch {
            // Closing the window cancels the work.
            if !(error is CancellationError) { state = .failed(error.localizedDescription) }
        }
    }

    private func measured(_ done: Double) {
        switch state {
        case .preparing, .measuring: state = .measuring(done)
        default: break
        }
    }

    private func hovered(_ hover: ModelView.Hover?) {
        var next: Readout?
        if let hover, let grid,
            let point = grid.visiblePoint(
                from: hover.origin,
                along: hover.direction,
                section: isSectioned ? cut : nil
            )
        {
            next = Readout(
                location: hover.location,
                thickness: grid.thickness(at: point.position, inward: point.inward)
            )
        }
        if readout != next { readout = next }
    }

    private func showCut() {
        view?.section = isSectioned ? cut : nil
    }
}
