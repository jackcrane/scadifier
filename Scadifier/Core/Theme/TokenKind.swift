/// Semantic token categories the theme assigns colors to.
nonisolated enum TokenKind: String, CaseIterable, Sendable {
    case comment
    case keyword
    case preprocessor
    case declaration
    case builtinModule
    case builtinFunction
    case moduleName
    case functionName
    case variable
    case parameter
    case specialVariable
    case constant
    case number
    case string
    case escape
    case path
    case operatorSymbol
    case modifier
    case punctuation

    /// Maps a highlight-query capture name onto a token kind. Unlisted names fall
    /// back to their parent (`a.b.c` → `a.b` → `a`).
    static func forCapture(_ name: String) -> TokenKind? {
        var name = Substring(name)
        while true {
            if let kind = captureNames[String(name)] { return kind }
            guard let dot = name.lastIndex(of: ".") else { return nil }
            name = name[..<dot]
        }
    }

    private static let captureNames: [String: TokenKind] = [
        "comment": .comment,
        "keyword": .keyword,
        "keyword.import": .preprocessor,
        "keyword.modifier": .modifier,
        "keyword.conditional.ternary": .operatorSymbol,
        "function": .declaration,
        "function.call": .functionName,
        "function.method": .declaration,
        "function.method.call": .moduleName,
        "function.builtin": .builtinModule,
        "function.builtin.value": .builtinFunction,
        "variable": .variable,
        "variable.parameter": .parameter,
        "variable.member": .variable,
        "variable.builtin": .specialVariable,
        "constant": .variable,
        "constant.builtin": .constant,
        "boolean": .keyword,
        "number": .number,
        "string": .string,
        "string.escape": .escape,
        "string.special": .path,
        "operator": .operatorSymbol,
        "punctuation": .punctuation,
    ]
}
