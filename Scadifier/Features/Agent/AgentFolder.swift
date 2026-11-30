import Foundation

nonisolated struct AgentFile: Equatable {
    /// From the project folder.
    var path: String
    var bytes: Int

    var isSource: Bool { (path as NSString).pathExtension.lowercased() == "scad" }
}

/// The project folder the assistant's file is part of. Paths are from the folder.
protocol AgentFolder: AnyObject {
    var name: String { get }
    var root: URL { get }
    /// The file the run is about.
    var activePath: String { get }
    /// The `.scad` files, and those they can import.
    func files() -> [AgentFile]
    /// As it is being typed, if it is open; `nil` if there is no such text file.
    func text(of path: String) -> String?
    func hasUnsavedChanges(_ path: String) -> Bool
    /// Saves the text, making the file and its folders if need be; `nil` moves the
    /// file to the Trash.
    func write(_ text: String?, to path: String) throws
    /// Moves a file, keeping what includes and uses it, and what it reads, pointing
    /// at the same files.
    func move(_ path: String, to destination: String) throws
    /// Brings the file up in a tab.
    func show(_ path: String)
}

extension AgentFolder {
    /// Every `.scad` file's text.
    func sources() -> [String: String] {
        let found = files().filter(\.isSource).compactMap { file in
            text(of: file.path).map { (file.path, $0) }
        }
        return Dictionary(found) { first, _ in first }
    }

    /// Whether going back to `checkpoint` would alter anything.
    func differs(from checkpoint: Checkpoint, after changes: [FileChange]) -> Bool {
        let since = FileChange.net(changes.dropFirst(checkpoint.changes ?? 0))
        return since.contains { text(of: $0.path) != $0.before }
            || checkpoint.changes == nil && text(of: activePath) != checkpoint.text
    }

    /// Puts back what has been altered since `checkpoint`. A file since altered by
    /// someone else is left as it is, and named in `skipped`.
    func restore(
        _ checkpoint: Checkpoint,
        undoing changes: [FileChange]
    ) -> (made: [FileChange], skipped: [String]) {
        var made: [FileChange] = []
        var skipped: [String] = []
        // What comes back goes first, so that nothing is ever without its file.
        let net = FileChange.net(changes.dropFirst(checkpoint.changes ?? 0))
        for change in net.filter({ $0.before != nil }) + net.filter({ $0.before == nil }) {
            let current = text(of: change.path)
            guard current != change.before else { continue }
            guard current == change.after, (try? write(change.before, to: change.path)) != nil else {
                skipped.append(change.path)
                continue
            }
            made.append(FileChange(path: change.path, before: current, after: change.before))
        }
        // A checkpoint from before there was a project holds the one file's text.
        if checkpoint.changes == nil, !skipped.contains(activePath) {
            let current = text(of: activePath)
            if current != checkpoint.text {
                if (try? write(checkpoint.text, to: activePath)) != nil {
                    made.append(FileChange(path: activePath, before: current, after: checkpoint.text))
                } else {
                    skipped.append(activePath)
                }
            }
        }
        return (made, skipped)
    }
}
