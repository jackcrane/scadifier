/// Choices made in a conflicted file and not yet saved.
struct GitConflictDraft: Equatable {
    /// The file as it was when they were made; they mean nothing for another.
    var text: String
    var choices: [Int: GitConflictText.Choice] = [:]
}
