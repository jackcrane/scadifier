import Foundation

/// Reads a project folder: its `.scad` files, however deeply nested, and the
/// outline of each, as the entries of one tree.
nonisolated enum ProjectScan {
    /// Far beyond real projects; a home folder opened by mistake stops here.
    static let maximumFiles = 2_000
    static let maximumDepth = 12
    private static let maximumBytes = 1_000_000

    /// What was learned of a file, kept until it is written again.
    struct File: Sendable, Equatable {
        var modified: Date
        var symbols: [OutlineItem]
    }

    struct Result: Sendable {
        var items: [OutlineItem] = []
        /// By path.
        var files: [String: File] = [:]
        /// Some files were left out.
        var isTruncated = false
    }

    static func folderID(_ path: String) -> String { "folder:\(path)" }
    static func documentID(_ path: String) -> String { "file:\(path)" }

    @concurrent
    static func scan(_ root: URL, reusing known: [String: File]) async -> Result {
        var result = Result()
        result.items = items(in: root, depth: 0, known: known, into: &result)
        return result
    }

    /// A file's own entries as part of a project: each knows its file, and no two
    /// files' entries share an identity.
    static func place(_ symbols: [OutlineItem], in file: String?, id: String) -> [OutlineItem] {
        symbols.map { item in
            var item = item
            item.file = file
            item.id = id + item.id
            item.children = place(item.children, in: file, id: id)
            return item
        }
    }

    static func document(name: String, file: String?, id: String, symbols: [OutlineItem]) -> OutlineItem {
        OutlineItem(
            id: id,
            kind: .document,
            name: name,
            nameRange: NSRange(location: 0, length: 0),
            range: NSRange(location: 0, length: 0),
            children: place(symbols, in: file, id: id),
            file: file
        )
    }

    private static func items(
        in folder: URL,
        depth: Int,
        known: [String: File],
        into result: inout Result
    ) -> [OutlineItem] {
        guard depth < maximumDepth, !Task.isCancelled else { return [] }
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .contentModificationDateKey]
        let found =
            (try? FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: keys,
                options: .skipsHiddenFiles
            )) ?? []

        var folders: [OutlineItem] = []
        var documents: [OutlineItem] = []
        for url in found.sorted(by: {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }) {
            let values = try? url.resourceValues(forKeys: Set(keys))
            let path = url.path(percentEncoded: false)
            if values?.isDirectory == true {
                guard values?.isPackage != true else { continue }
                let children = items(in: url, depth: depth + 1, known: known, into: &result)
                // A folder with nothing to open in it is only in the way.
                guard !children.isEmpty else { continue }
                let clean = path.hasSuffix("/") ? String(path.dropLast()) : path
                folders.append(
                    OutlineItem(
                        id: folderID(clean),
                        kind: .folder,
                        name: url.lastPathComponent,
                        nameRange: NSRange(location: 0, length: 0),
                        range: NSRange(location: 0, length: 0),
                        children: children
                    )
                )
            } else if url.pathExtension.lowercased() == "scad" {
                guard result.files.count < maximumFiles else {
                    result.isTruncated = true
                    break
                }
                let modified = values?.contentModificationDate ?? .distantPast
                let file =
                    known[path].flatMap { $0.modified == modified ? $0 : nil }
                    ?? File(modified: modified, symbols: symbols(of: url))
                result.files[path] = file
                documents.append(
                    document(
                        name: url.lastPathComponent,
                        file: path,
                        id: documentID(path),
                        symbols: file.symbols
                    )
                )
            }
        }
        return folders + documents
    }

    private static func symbols(of url: URL) -> [OutlineItem] {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maximumBytes,
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }
        return SyntaxOutline.outline(of: SyntaxTree.parse(text), text: Array(text.utf16))
    }
}
