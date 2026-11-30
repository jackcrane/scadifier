import Foundation
import Observation
import simd

/// A conflicted file built three ways: as the current branch has it, as it is coming
/// in, and as the choices made so far would leave it. The three views turn together.
@Observable
final class GitConflictPreviewModel {
    struct Pane: Identifiable {
        let id: Int
        let viewer = ViewerModel()
        var isMissing = false
    }

    private(set) var panes = [Pane(id: 0), Pane(id: 1), Pane(id: 2)]
    @ObservationIgnored private var copies: [GitTreeCopy] = []
    @ObservationIgnored private var loaded: String?
    @ObservationIgnored private var needsFraming = true
    @ObservationIgnored private var isLinked = false

    private func link() {
        guard !isLinked else { return }
        let views = panes.compactMap(\.viewer.view)
        guard views.count == panes.count else { return }
        isLinked = true
        for (index, view) in views.enumerated() {
            view.fitsFirstModel = false
            let others = views.enumerated().filter { $0.offset != index }.map(\.element)
            // Weakly, or the views would keep each other for good.
            let first = others[0]
            let second = others[1]
            view.onCameraChange = { [weak first, weak second] camera in
                first?.camera = camera
                second?.camera = camera
            }
        }
    }

    /// `result` is the file's text as it would be saved.
    func load(_ path: String, result: String, from repository: GitRepository) async {
        link()
        if loaded != path {
            needsFraming = true
            copies = []
            for (index, revision) in ["HEAD", "MERGE_HEAD"].enumerated() {
                var file: URL?
                var text = ""
                if let copy = try? GitTreeCopy(), (try? await repository.export(revision, to: copy)) != nil {
                    copies.append(copy)
                    let url = copy.root.appending(path: path)
                    if let read = try? String(contentsOf: url, encoding: .utf8) {
                        file = url
                        text = read
                    }
                }
                guard !Task.isCancelled else { return }
                panes[index].isMissing = file == nil
                if let file { build(panes[index], text, in: file.deletingLastPathComponent()) }
            }
            loaded = path
        }
        let folder = repository.root.appending(path: path).deletingLastPathComponent()
        build(panes[2], result, in: folder)
    }

    private func build(_ pane: Pane, _ text: String, in directory: URL) {
        let viewer = pane.viewer
        viewer.source = { text }
        viewer.directory = directory
        if viewer.backend == nil {
            viewer.backend = CompilerAccess.backend()
        } else {
            viewer.render()
        }
    }

    var isSettled: Bool {
        panes.allSatisfy { pane in
            switch pane.viewer.state {
            case .finished, .failed, .noCompiler: true
            default: pane.isMissing
            }
        }
    }

    func frameOnce() {
        guard needsFraming, isSettled else { return }
        needsFraming = false
        frame()
    }

    func frame() {
        let meshes = panes.filter { !$0.isMissing }.map(\.viewer.model.mesh).filter { !$0.isEmpty }
        guard let first = meshes.first else { return }
        let minimum = meshes.reduce(first.minimum) { simd_min($0, $1.minimum) }
        let maximum = meshes.reduce(first.maximum) { simd_max($0, $1.maximum) }
        for pane in panes {
            pane.viewer.view?.frame(minimum: minimum, maximum: maximum)
        }
    }
}
