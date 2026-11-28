import Foundation

nonisolated enum SymbolKind: String, Sendable, CaseIterable {
    case module
    case function
    case variable
    /// A modifier or operator, documented but never completed.
    case operation
}

/// Something that can be completed, with the documentation shown beside it.
nonisolated struct Symbol: Sendable, Hashable, Identifiable {
    var name: String
    var kind: SymbolKind
    var signature: String
    /// One simple sentence.
    var summary: String
    /// A slightly longer explanation.
    var details: String
    var documentationURL: URL?
    /// Whether accepting the completion should add parentheses.
    var isCallable: Bool
    var takesArguments: Bool

    var id: String { "\(kind.rawValue):\(name)" }
}
