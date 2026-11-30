import Foundation
import Observation

/// A folder opened as a project: what is in it, and how its outline is being looked at.
@Observable
final class ProjectModel {
    let root: URL
    /// `nil` until the folder has been read.
    private(set) var items: [OutlineItem]?
    private(set) var isTruncated = false
    /// What the outline is filtered by and what is open in it.
    let outline = OutlineModel()
    /// Its repository, if it has or is to have one.
    @ObservationIgnored private(set) lazy var git = GitModel(root: root)

    @ObservationIgnored private var files: [String: ProjectScan.File] = [:]
    /// Held open for the sandbox, for the files and for the compiler reading them.
    @ObservationIgnored private var accessed: Bool

    init(root: URL) {
        accessed = root.startAccessingSecurityScopedResource()
        self.root = root
    }

    var name: String { root.lastPathComponent }

    func isFolder(at url: URL) -> Bool {
        FileIdentity.path(of: url) == FileIdentity.path(of: root)
    }

    /// Reads the folder again. `true` if a file was added, removed or written since
    /// the last time.
    @discardableResult
    func rescan() async -> Bool {
        let result = await ProjectScan.scan(root, reusing: files)
        let changed =
            items != nil && files.mapValues(\.modified) != result.files.mapValues(\.modified)
        files = result.files
        if items != result.items { items = result.items }
        isTruncated = result.isTruncated
        return changed
    }

    func release() {
        if accessed { root.stopAccessingSecurityScopedResource() }
        accessed = false
    }
}

extension [OutlineItem] {
    /// The entries leading to the one with this identity, and that one.
    func trail(to id: String) -> [OutlineItem] {
        for item in self {
            if item.id == id { return [item] }
            let below = item.children.trail(to: id)
            if !below.isEmpty { return [item] + below }
        }
        return []
    }

    /// The same tree with one file's entries replaced.
    func replacing(documentID id: String, with document: OutlineItem) -> [OutlineItem] {
        map { item in
            if item.id == id { return document }
            guard item.kind == .folder else { return item }
            var item = item
            item.children = item.children.replacing(documentID: id, with: document)
            return item
        }
    }
}
