import Foundation
import simd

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
    /// How far along refining the result on screen is, from 0 to 1; `nil` when not.
    private(set) var refinement: Double?
    @ObservationIgnored private var isComplete = false

    /// Figures about refining, for whoever wants to look closer.
    struct Details {
        var started = Date.now
        var cubesDone = 0
        /// Estimated for grids not started yet.
        var cubesRemaining = 0
        /// Between the first, coarse result and the one on screen.
        var averageError: Float = 0
        var averageErrorShare: Float = 0
    }

    private(set) var details = Details()
    @ObservationIgnored private var firstGrid: ThicknessGrid?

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

    /// Turns the section view on, across `axis`. A cut already on that axis stays
    /// where it is.
    func section(along axis: SectionCut.Axis) {
        if cut.axis != axis { cut(along: axis) }
        isSectioned = true
    }

    /// Measures coarsely to have something to show, then ever more finely, showing
    /// each result as it is ready.
    func run(
        source: String,
        directory: URL? = nil,
        backend: (any ModelBackend)? = CompilerAccess.backend(),
        levels: [Int] = ThicknessGrid.levels,
        interval: Duration = .milliseconds(500)
    ) async {
        // The window's task starts again if its view comes back.
        guard !isComplete else { return }
        guard let backend else {
            state = .failed(String(localized: "No compiler. Choose one in Settings."))
            return
        }
        defer { refinement = nil }
        do {
            if grid == nil { state = .rendering }
            let model = try await backend.render(source: source, directory: directory)
            if model.isFlat {
                state = .failed(String(localized: "2D shapes have no wall thickness."))
                return
            }
            if grid == nil { state = .preparing }

            // The first level is over at once; the bar counts the rest by their points.
            let total = Double(levels.dropFirst().reduce(0, +))
            var before = 0
            let mesh = model.mesh
            var previous: ThicknessGrid?
            var cubesBefore = 0
            let size = simd_max(mesh.size, SIMD3(repeating: 0))
            for (number, points) in levels.enumerated() {
                let counted = number == 0 ? 0 : points
                let start = before
                let measuredBefore = cubesBefore
                let finer = try await ThicknessGrid.measure(
                    mesh,
                    points: points,
                    // The first level is quick and rough; the rest share one surface.
                    detail: number == 0 ? nil : min(100_000, levels.last ?? points),
                    after: previous,
                    interval: interval
                ) { [weak self] done in
                    await self?.measured(done, overall: (Double(start) + done * Double(counted)) / total)
                } cubes: { [weak self] done, total in
                    guard number > 0 else { return }
                    // Finer grids have about the same share of their cubes inside.
                    let share = Double(total) / Self.boxCubes(size, points)
                    let later = levels[(number + 1)...].reduce(0) { $0 + Self.boxCubes(size, $1) * share }
                    await self?.counted(measuredBefore + done, remaining: total - done + Int(later))
                } partial: { [weak self] step in
                    await self?.show(step, of: mesh)
                }
                before += counted
                if number > 0 { cubesBefore += finer.cells.count }
                previous = finer
                show(finer, of: mesh)
            }
            isComplete = true
            if grid == nil {
                state = .failed(
                    model.mesh.vertices.isEmpty
                        ? String(localized: "The program builds nothing to measure.")
                        : String(localized: "Nothing in the model could be measured.")
                )
            }
        } catch {
            // Closing the window cancels the work. A result already shown stays.
            if !(error is CancellationError), grid == nil {
                state = .failed(error.localizedDescription)
            }
        }
    }

    private func show(_ finer: ThicknessGrid, of mesh: Mesh) {
        // A coarse grid can miss everything a finer one will find.
        guard finer.maximumThickness > 0 else { return }
        let isFirst = grid == nil
        state = .finished(finer)
        if isFirst {
            cut(along: cut.axis)
            firstGrid = finer
            details = Details()
        } else if let firstGrid {
            let difference = finer.averageDifference(from: firstGrid)
            details.averageError = difference.thickness
            details.averageErrorShare = difference.share
        }
        view?.show(mesh, thickness: finer)
    }

    /// Cubes in the whole box around a model of `size`, inside it or not.
    private nonisolated static func boxCubes(_ size: SIMD3<Float>, _ points: Int) -> Double {
        let counts = ThicknessGrid.layout(for: size, count: points).counts
        return Double(counts.x) * Double(counts.y) * Double(counts.z)
    }

    private func counted(_ done: Int, remaining: Int) {
        details.cubesDone = done
        details.cubesRemaining = remaining
    }

    private func measured(_ done: Double, overall: Double) {
        switch state {
        case .preparing, .measuring: state = .measuring(done)
        case .finished: refinement = min(overall, 1)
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
                thickness: grid.thickness(at: point.position, inward: point.inward, cut: point.cut)
            )
        }
        if readout != next { readout = next }
    }

    private func showCut() {
        view?.section = isSectioned ? cut : nil
    }
}
