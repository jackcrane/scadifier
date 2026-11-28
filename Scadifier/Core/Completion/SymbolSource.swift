import Foundation

/// What a source may use to decide which symbols apply.
nonisolated struct CompletionContext: Sendable {
    /// The identifier fragment before the caret, including any leading `$`.
    var prefix: String
    /// Text and caret, for sources that offer symbols from the file or its includes.
    var text: String
    var caret: Int
}

/// Supplies completable symbols. Built-ins are the only source so far; symbols from
/// the current file, `include`/`use` files and libraries are further conformances
/// handed to `CompletionEngine`.
nonisolated protocol SymbolSource: Sendable {
    func symbols(in context: CompletionContext) async -> [Symbol]
}

nonisolated struct BuiltinSymbolSource: SymbolSource {
    func symbols(in context: CompletionContext) async -> [Symbol] {
        BuiltinSymbols.all
    }
}
