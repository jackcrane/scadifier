/// The git status of each changed file and of the folders holding them, by path.
struct GitStatusMarks {
    private var kinds: [String: GitSnapshot.Change.Kind] = [:]

    init(root: String = "", snapshot: GitSnapshot? = nil) {
        for change in snapshot?.changes ?? [] {
            kinds[root + "/" + change.path] = change.kind
            // A folder takes the color of what is in it, a conflict before all else.
            var folder = change.path
            while let slash = folder.lastIndex(of: "/") {
                folder = String(folder[..<slash])
                let key = root + "/" + folder
                if kinds[key] != .conflicted {
                    kinds[key] = change.kind == .conflicted ? .conflicted : .modified
                }
            }
        }
    }

    subscript(path: String?) -> GitSnapshot.Change.Kind? {
        path.flatMap { kinds[$0] }
    }
}
