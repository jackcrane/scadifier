import Foundation

/// The files of one commit, written out somewhere temporary for as long as this is
/// kept, so that they can be built as they were.
nonisolated final class GitTreeCopy: Sendable {
    /// Holds what the copy is made with as well as the copy.
    let scratch: URL
    /// Where the files are, laid out as in the project.
    var root: URL { scratch.appending(path: "tree", directoryHint: .isDirectory) }

    init() throws {
        scratch = FileManager.default.temporaryDirectory.appending(path: "tree-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: scratch.appending(path: "tree"),
            withIntermediateDirectories: true
        )
    }

    deinit {
        try? FileManager.default.removeItem(at: scratch)
    }
}
