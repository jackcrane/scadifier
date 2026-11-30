/// What a window shows of git in place of its editor and viewer.
enum GitViewSelection: Equatable {
    /// Changes not yet committed, to one file or, with `nil`, to all of them.
    case changes(path: String?)
    /// The history, with one commit picked out.
    case history(commit: String?)
    /// The files a merge could not combine, with one picked out.
    case conflicts(path: String?)
}
