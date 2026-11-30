import Foundation
import Observation
import simd

/// One model of the project as it was and as it is, or as it was before and after a
/// commit, each built from its own files.
@Observable
final class GitComparisonModel {
    struct Request: Equatable {
        /// `nil` where there is nothing earlier.
        var before: String?
        /// `nil` for the files as they are on disk.
        var after: String?
        /// Files that changed, which are the likeliest to be looked at.
        var changed: [String]
        /// The one file asked about, if only one was.
        var path: String?
        /// Where a renamed file was.
        var originals: [String: String] = [:]
    }

    struct Side {
        let viewer = ViewerModel()
        /// The file to build, if this side has it.
        var file: URL?
        var text = ""
    }

    enum DifferenceState: Equatable {
        case building
        case ready(isSame: Bool)
        case failed(String)
    }

    /// The view between the two, which shows where their solids differ.
    @ObservationIgnored private(set) lazy var differenceView: ModelView? = SceneRenderer().map {
        let view = ModelView(renderer: $0)
        view.style = .shadedWithEdges
        return view
    }
    private(set) var difference = DifferenceState.building
    @ObservationIgnored private var differenceMesh = Mesh()
    @ObservationIgnored private var differenceTask: Task<Void, Never>?

    /// How each file differs, once `isSorted`.
    private(set) var changes: [String: GitModelChange] = [:]
    /// Whether every file has been looked at, so that there is something to say.
    private(set) var isSorted = false
    @ObservationIgnored private var found: [String: (fingerprint: Int, change: GitModelChange)] = [:]
    @ObservationIgnored private var sortTask: Task<Void, Never>?

    /// The files under the headings of how they differ; one unnamed group when none
    /// of them does.
    var groups: [(change: GitModelChange?, files: [String])] {
        guard files.contains(where: { changes[$0] ?? .unchanged != .unchanged }) else {
            return [(nil, files)]
        }
        return GitModelChange.allCases.compactMap { change in
            let listed = files.filter { changes[$0] ?? .unchanged == change }
            return listed.isEmpty ? nil : (change, listed)
        }
    }

    private func changesGeometry(_ change: GitModelChange?) -> Bool {
        change == .geometry || change == .geometryAndCode
    }

    /// Whether `path` builds a different solid than it did.
    func changesGeometry(of path: String) -> Bool {
        changesGeometry(changes[path])
    }

    /// Whether there is a model to look at: the one file asked about, or else any.
    var hasGeometryChange: Bool {
        if let path = request?.path { return changesGeometry(of: path) }
        return changes.values.contains(where: changesGeometry)
    }

    /// The `.scad` files either side has.
    private(set) var files: [String] = []
    private(set) var entry: String?
    private(set) var before = Side()
    private(set) var after = Side()
    private(set) var isLoading = true
    private(set) var failure: String?

    private var request: Request?
    /// The file picked by hand, and what the one on show was built from.
    @ObservationIgnored private var chosen: String?
    @ObservationIgnored private var shownFingerprint: Int?
    @ObservationIgnored private var beforeRoot: URL?
    @ObservationIgnored private var afterRoot: URL?
    @ObservationIgnored private var copies: [GitTreeCopy] = []
    /// Both are framed alike, once, when each has had its turn at building.
    @ObservationIgnored private var needsFraming = true
    @ObservationIgnored private var isLinked = false

    private var sides: [Side] { [before, after] }

    /// Moving any view moves the others, so they are always looked at alike.
    private func link() {
        guard !isLinked, let first = before.viewer.view, let second = after.viewer.view,
            let middle = differenceView
        else { return }
        isLinked = true
        let views = [first, middle, second]
        for view in views {
            view.fitsFirstModel = false
            let others = views.filter { $0 !== view }
            // Weakly, or the views would keep each other for good.
            let one = others[0]
            let other = others[1]
            view.onCameraChange = { [weak one, weak other] camera in
                one?.camera = camera
                other?.camera = camera
            }
        }
    }

    func load(_ new: Request, from repository: GitRepository) async {
        let isSameModel = request?.path == new.path && request?.changed == new.changed
        // Reading the same comparison again leaves what is on show until there is
        // something new to say.
        if !isSameModel {
            entry = nil
            chosen = nil
            isSorted = false
            needsFraming = true
        }
        do {
            // Copies are kept when only the files on disk may have changed.
            if request?.before != new.before || request?.after != new.after {
                copies = []
                beforeRoot = try await copy(new.before, from: repository)
                afterRoot =
                    if let revision = new.after {
                        try await copy(revision, from: repository)
                    } else {
                        repository.root
                    }
            }
            guard !Task.isCancelled else { return }
            request = new
            files = Set(Self.sources(in: beforeRoot) + Self.sources(in: afterRoot))
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            failure = nil
            sortFiles()
        } catch is CancellationError {
            return
        } catch {
            failure = error.localizedDescription
        }
        isLoading = false
    }

    /// Works out which files differ, building only those that could build otherwise.
    private func sortFiles() {
        sortTask?.cancel()
        let files = files
        let originals = request?.originals ?? [:]
        let old = beforeRoot
        let new = afterRoot
        let backend = CompilerAccess.backend() as? OpenSCADBackend
        sortTask = Task { [weak self] in
            var result: [String: GitModelChange] = [:]
            var fingerprints: [String: Int] = [:]
            let program = { (root: URL?, file: String) -> OpenSCADBackend.Program? in
                guard let url = root?.appending(path: file),
                    let text = try? String(contentsOf: url, encoding: .utf8)
                else { return nil }
                return (source: text, directory: url.deletingLastPathComponent())
            }
            // One at a time.
            for path in files {
                let reading = GitModelChange.read(path, original: originals[path], before: old, after: new)
                guard !Task.isCancelled else { return }
                fingerprints[path] = reading.fingerprint
                if let known = self?.found[path], known.fingerprint == reading.fingerprint {
                    result[path] = known.change
                    continue
                }
                var isDifferent = false
                if reading.inputs, let backend {
                    // What has no solid to compare is sorted by its text.
                    let difference = try? await backend.difference(
                        before: program(old, originals[path] ?? path),
                        after: program(new, path)
                    )
                    guard !Task.isCancelled else { return }
                    isDifferent = difference?.isSame == false
                } else {
                    await Task.yield()
                }
                let change = GitModelChange(code: reading.code, geometry: isDifferent)
                result[path] = change
                self?.found[path] = (reading.fingerprint, change)
            }
            guard !Task.isCancelled, let self else { return }
            changes = result
            isSorted = true
            present(fingerprints)
        }
    }

    /// Puts up the file picked, or else the likeliest to be looked at, building it
    /// again only if what it builds from has changed.
    private func present(_ fingerprints: [String: Int]) {
        let wanted =
            chosen.flatMap { files.contains($0) ? $0 : nil }
            ?? [request?.path, "main.scad"].compactMap { $0 }.first(where: changesGeometry(of:))
            ?? files.first(where: changesGeometry(of:))
        let fingerprint = wanted.flatMap { fingerprints[$0] }
        guard wanted != entry || fingerprint != shownFingerprint else { return }
        shownFingerprint = fingerprint
        show(wanted)
    }

    private func copy(_ revision: String?, from repository: GitRepository) async throws -> URL? {
        guard let revision else { return nil }
        let copy = try GitTreeCopy()
        try await repository.export(revision, to: copy)
        copies.append(copy)
        return copy.root
    }

    private static func sources(in root: URL?) -> [String] {
        guard let root,
            let found = FileManager.default.enumerator(atPath: root.path)
        else { return [] }
        var files: [String] = []
        for case let path as String in found {
            // Not what git or the system keeps out of sight.
            let isHidden = path.split(separator: "/").contains { $0.hasPrefix(".") }
            if !isHidden, (path as NSString).pathExtension.lowercased() == "scad" { files.append(path) }
            if files.count >= 500 { break }
        }
        return files
    }

    /// A file picked by hand.
    func pick(_ path: String?) {
        chosen = path
        show(path)
    }

    /// Builds a file on both sides, if it has a solid that differs between them.
    private func show(_ path: String?) {
        if path != entry { needsFraming = true }
        entry = path
        guard let path, changesGeometry(of: path) else {
            differenceTask?.cancel()
            return
        }
        link()
        build(&before, root: beforeRoot, path: request?.originals[path] ?? path)
        build(&after, root: afterRoot, path: path)
        compare()
    }

    private func program(_ side: Side) -> OpenSCADBackend.Program? {
        side.file.map { (source: side.text, directory: $0.deletingLastPathComponent()) }
    }

    /// Builds what differs between the two sides.
    private func compare() {
        differenceTask?.cancel()
        // The last answer stays on show while this one is worked out, so that
        // reading the same files again does not blink.
        difference = .building
        guard let backend = CompilerAccess.backend() as? OpenSCADBackend else {
            difference = .failed(String(localized: "No compiler is available."))
            return
        }
        let old = program(before)
        let new = program(after)
        differenceTask = Task { [weak self] in
            do {
                let built = try await backend.difference(before: old, after: new)
                guard !Task.isCancelled, let self else { return }
                differenceMesh = built.mesh
                differenceView?.show(built.mesh)
                difference = .ready(isSame: built.isSame)
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                self?.differenceMesh = Mesh()
                self?.differenceView?.show(Mesh())
                self?.difference = .failed(error.localizedDescription)
            }
        }
    }

    private func build(_ side: inout Side, root: URL?, path: String?) {
        var file: URL?
        var text = ""
        if let root, let path {
            let url = root.appending(path: path)
            if let read = try? String(contentsOf: url, encoding: .utf8) {
                file = url
                text = read
            }
        }
        side.file = file
        side.text = text
        guard let file else { return }
        let viewer = side.viewer
        viewer.source = { text }
        viewer.directory = file.deletingLastPathComponent()
        if viewer.backend == nil {
            viewer.backend = CompilerAccess.backend()
        } else {
            viewer.render()
        }
    }

    /// Whether both have finished trying.
    var isSettled: Bool {
        guard difference != .building else { return false }
        return sides.allSatisfy { side in
            switch side.viewer.state {
            case .finished, .failed, .noCompiler: true
            default: side.file == nil
            }
        }
    }

    func frameOnce() {
        guard needsFraming, isSettled else { return }
        needsFraming = false
        frame()
    }

    /// Fits both views to what the two models take up together.
    func frame() {
        let meshes =
            (sides.filter { $0.file != nil }.map(\.viewer.model.mesh) + [differenceMesh]).filter {
                !$0.isEmpty
            }
        guard let first = meshes.first else { return }
        let minimum = meshes.reduce(first.minimum) { simd_min($0, $1.minimum) }
        let maximum = meshes.reduce(first.maximum) { simd_max($0, $1.maximum) }
        for view in sides.map(\.viewer.view) + [differenceView] {
            view?.frame(minimum: minimum, maximum: maximum)
        }
    }

    /// Looks from a standard direction. The other view follows.
    func look(_ preset: OrbitCamera.Preset) {
        (after.file == nil ? before : after).viewer.look(preset)
    }

    var showsGrid = true {
        didSet {
            for side in sides { side.viewer.showsGrid = showsGrid }
            differenceView?.showsGrid = showsGrid
        }
    }
    var showsDimensions = false {
        didSet {
            for side in sides { side.viewer.showsDimensions = showsDimensions }
            differenceView?.showsDimensions = showsDimensions
        }
    }
    var isOrthographic = false {
        didSet {
            for side in sides { side.viewer.isOrthographic = isOrthographic }
            differenceView?.prefersOrthographic = isOrthographic
        }
    }
}
