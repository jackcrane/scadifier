import CoreFoundation

extension EditorTheme {
    /// The bundled theme, matching Xcode's Default (Light) and Default (Dark).
    /// Colors and metrics are taken from Xcode's own `.xccolortheme` files.
    nonisolated static let scadifier = EditorTheme(
        name: "Default",
        fontSize: 12,
        lineHeightMultiple: 1.15,
        background: ThemeColor(0xFFFFFF, 0x1F1F24),
        text: ThemeColor(0x000000, 0xFFFFFF, alpha: (0.85, 0.85)),
        secondaryText: ThemeColor(0x000000, 0xFFFFFF, alpha: (0.55, 0.55)),
        caret: ThemeColor(0x000000, 0xFFFFFF),
        selection: ThemeColor(0xA4CDFF, 0x515B70),
        currentLine: ThemeColor(0xE8F2FF, 0x23252B),
        separator: ThemeColor(0x000000, 0xFFFFFF, alpha: (0.10, 0.10)),
        gutterBackground: ThemeColor(0xFFFFFF, 0x1F1F24),
        gutterText: ThemeColor(0xA6A6A6, 0x747478),
        gutterActiveText: ThemeColor(0x000000, 0xFFFFFF, alpha: (0.85, 0.85)),
        foldControl: ThemeColor(0xA6A6A6, 0x747478),
        foldPlaceholderBackground: ThemeColor(0x000000, 0xFFFFFF, alpha: (0.09, 0.13)),
        foldPlaceholderText: ThemeColor(0x000000, 0xFFFFFF, alpha: (0.60, 0.60)),
        bracketMatchBackground: ThemeColor(0xFFE45C, 0xFFE45C, alpha: (0.45, 0.28)),
        bracketMatchBorder: ThemeColor(0xE0B400, 0xC9A92C, alpha: (0.80, 0.80)),
        error: ThemeColor(0xF74A4A, 0xF74A4A),
        warning: ThemeColor(0xEFB759, 0xEFB759),
        success: ThemeColor(0x277E1E, 0x4FC941),
        popupBackground: ThemeColor(0xF6F6F6, 0x2B2C31),
        popupBorder: ThemeColor(0x000000, 0xFFFFFF, alpha: (0.14, 0.16)),
        popupSelection: ThemeColor(0x0A64D6, 0x0A5CC4),
        popupSelectionText: ThemeColor(0xFFFFFF, 0xFFFFFF),
        popupLink: ThemeColor(0x0E0EFF, 0x5482FF),
        minimapViewport: ThemeColor(0x000000, 0xFFFFFF, alpha: (0.07, 0.09)),
        tokens: [
            .comment: ThemeColor(0x5D6C79, 0x6C7986),
            .keyword: ThemeColor(0x9B2393, 0xFC5FA3),
            .preprocessor: ThemeColor(0x643820, 0xFD8F3F),
            .declaration: ThemeColor(0x0F68A0, 0x41A1C0),
            .builtinModule: ThemeColor(0x6C36A9, 0xA167E6),
            .builtinFunction: ThemeColor(0x6C36A9, 0xA167E6),
            .moduleName: ThemeColor(0x326D74, 0x67B7A4),
            .functionName: ThemeColor(0x326D74, 0x67B7A4),
            .specialVariable: ThemeColor(0x6C36A9, 0xA167E6),
            .constant: ThemeColor(0x6C36A9, 0xA167E6),
            .number: ThemeColor(0x1C00CF, 0xD0BF69),
            .string: ThemeColor(0xC41A16, 0xFC6A5D),
            .escape: ThemeColor(0x1C00CF, 0xD0BF69),
            .path: ThemeColor(0xC41A16, 0xFC6A5D),
            .modifier: ThemeColor(0x815F03, 0xBF8555),
        ],
        emphasized: [.keyword, .preprocessor]
    )
}
