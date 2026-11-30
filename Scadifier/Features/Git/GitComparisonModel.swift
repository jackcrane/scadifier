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

    /// The `.scad` files either side has.
    private(set) var files: [String] = []
    private(set) var entry: String?
    private(set) var before = Side()
    private(set) var after = Side()
    private(set) var isLoading = true
    private(set) var failure: String?

    @ObservationIgnored private var request: Request?
    @ObservationIgnored private var beforeRoot: URL?
    @ObservationIgnored private var afterRoot: URL?
    @ObservationIgnored private var copies: [GitTreeCopy] = []
    /// Both are framed alike, once, when each has had its turn at building.
    @ObservationIgnored private var needsFraming = true
    @ObservationIgnored private var isLinked = false

    private var sides: [Side] { [before, after] }

    /// Moving either view moves the other, so they are always looked at alike.
    private func link() {
        guard !isLinked, let first = before.viewer.view, let second = after.viewer.view else { return }
        isLinked = true
        first.fitsFirstModel = false
        second.fitsFirstModel = false
        first.onCameraChange = { [weak second] in second?.camera = $0 }
        second.onCameraChange = { [weak first] in first?.camera = $0 }
    }

    func load(_ new: Request, from repository: GitRepository) async {
        link()
        let isSameModel = request?.path == new.path && request?.changed == new.changed
        if !isSameModel {
            entry = nil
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
            show(entry.flatMap { files.contains($0) ? $0 : nil } ?? likeliest(new))
        } catch is CancellationError {
            return
        } catch {
            failure = error.localizedDescription
        }
        isLoading = false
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

    /// The file asked about; or else the one that puts the project together; or else
    /// one that changed.
    private func likeliest(_ request: Request) -> String? {
        [request.path, "main.scad"].compactMap { $0 }.first { files.contains($0) }
            ?? request.changed.first { files.contains($0) }
            ?? files.first
    }

    /// Builds a file on both sides.
    func show(_ path: String?) {
        if path != entry { needsFraming = true }
        entry = path
        build(&before, root: beforeRoot, path: path.map { request?.originals[$0] ?? $0 })
        build(&after, root: afterRoot, path: path)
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
        sides.allSatisfy { side in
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
        let meshes = sides.filter { $0.file != nil }.map(\.viewer.model.mesh).filter { !$0.isEmpty }
        guard let first = meshes.first else { return }
        let minimum = meshes.reduce(first.minimum) { simd_min($0, $1.minimum) }
        let maximum = meshes.reduce(first.maximum) { simd_max($0, $1.maximum) }
        for side in sides {
            side.viewer.view?.frame(minimum: minimum, maximum: maximum)
        }
    }

    /// Looks from a standard direction. The other view follows.
    func look(_ preset: OrbitCamera.Preset) {
        (after.file == nil ? before : after).viewer.look(preset)
    }

    var showsGrid = true {
        didSet { for side in sides { side.viewer.showsGrid = showsGrid } }
    }
    var showsDimensions = false {
        didSet { for side in sides { side.viewer.showsDimensions = showsDimensions } }
    }
    var isOrthographic = false {
        didSet { for side in sides { side.viewer.isOrthographic = isOrthographic } }
    }
}
