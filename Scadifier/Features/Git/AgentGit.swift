/// A project's repository as the assistant works on it.
protocol AgentGit: AnyObject {
    var model: GitModel { get }
    /// Files with changes the user has not saved, which git would not see.
    var unsavedFiles: [String] { get }
    /// Catches up with files git wrote, added or removed.
    func filesWritten()
    /// Asks the user before what cannot be taken back or reaches beyond this Mac.
    func confirm(_ title: String, _ detail: String, button: String) -> Bool
}
