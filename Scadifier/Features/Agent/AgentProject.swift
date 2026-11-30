import AppKit

/// What the assistant may read and change: the file in front, and the project
/// folder around it if there is one.
protocol AgentProject: AnyObject {
    var projectText: String { get }
    /// Goes up with every change to the text, the user's or the assistant's.
    var projectRevision: Int { get }
    var projectSelection: (lines: ClosedRange<Int>, text: String)? { get }
    func replaceProject(with text: String)
    /// Where relative paths in the text start.
    var projectDirectory: URL? { get }
    /// The folder paths may not leave.
    var projectRoot: URL? { get }
    /// `nil` for a file on its own.
    var folder: (any AgentFolder)? { get }
    /// `nil` for a file on its own.
    var git: (any AgentGit)? { get }
    /// Asks the user to make a project folder and move the file into it. `false` if
    /// they would not.
    func convertToProject(suggesting name: String?) -> Bool
}

extension AgentProject {
    var projectDirectory: URL? { nil }
    var projectRoot: URL? { nil }
    var folder: (any AgentFolder)? { nil }
    var git: (any AgentGit)? { nil }
    func convertToProject(suggesting name: String?) -> Bool { false }
}

extension EditorController: AgentProject {
    var projectText: String { String(text) }
    var projectRevision: Int { version }
    var projectDirectory: URL? { directory }
    var projectRoot: URL? { rootDirectory }

    var projectSelection: (lines: ClosedRange<Int>, text: String)? {
        let range = textView.selectedRange()
        guard range.length > 0 else { return nil }
        let first = lines.line(at: range.location) + 1
        let last = lines.line(at: NSMaxRange(range) - 1) + 1
        return (first...max(first, last), (text as NSString).substring(with: range))
    }

    /// One undo step, with what changed flashed.
    func replaceProject(with new: String) {
        guard let inserted = replaceChanged(with: new) else { return }
        textView.scrollRangeToVisible(inserted)
        if inserted.length > 0, textView.window != nil { textView.showFindIndicator(for: inserted) }
    }

    /// Takes the file as something else wrote it, as one undo step, leaving the
    /// view where it is.
    func reload(_ new: String) {
        _ = replaceChanged(with: new)
    }

    /// Replaces only the stretch that differs, and says where that now is; `nil` if
    /// nothing was changed.
    private func replaceChanged(with new: String) -> NSRange? {
        let change = ProjectText.change(from: text, to: new)
        guard change.range.length > 0 || !change.replacement.isEmpty, let storage = textView.textStorage
        else { return nil }
        folding.collapsed.forEach(expand)
        dismissPopups()
        textView.breakUndoCoalescing()
        guard textView.shouldChangeText(in: change.range, replacementString: change.replacement) else {
            return nil
        }
        storage.replaceCharacters(
            in: change.range,
            with: NSAttributedString(string: change.replacement, attributes: textView.typingAttributes)
        )
        textView.didChangeText()
        textView.breakUndoCoalescing()
        return NSRange(location: change.range.location, length: (change.replacement as NSString).length)
    }
}
