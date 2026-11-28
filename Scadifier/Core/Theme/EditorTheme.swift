import AppKit

/// A color with a light and a dark variant that follows the effective appearance.
nonisolated struct ThemeColor: Sendable, Equatable {
    var light: UInt32
    var dark: UInt32
    var lightAlpha: CGFloat = 1
    var darkAlpha: CGFloat = 1

    init(_ light: UInt32, _ dark: UInt32, alpha: (CGFloat, CGFloat) = (1, 1)) {
        self.light = light
        self.dark = dark
        lightAlpha = alpha.0
        darkAlpha = alpha.1
    }

    var nsColor: NSColor {
        let value = self
        return NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? value.dark : value.light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: isDark ? value.darkAlpha : value.lightAlpha
            )
        }
    }
}

/// Everything visual about the editor. Views read colors and metrics from here and
/// never define their own, so a theme picker only has to hand over another value.
nonisolated struct EditorTheme: Sendable, Equatable {
    var name: String

    var fontSize: CGFloat
    var lineHeightMultiple: CGFloat

    var background: ThemeColor
    var text: ThemeColor
    var secondaryText: ThemeColor
    var caret: ThemeColor
    var selection: ThemeColor
    var currentLine: ThemeColor
    var separator: ThemeColor

    var gutterBackground: ThemeColor
    var gutterText: ThemeColor
    var gutterActiveText: ThemeColor
    var foldControl: ThemeColor
    var foldPlaceholderBackground: ThemeColor
    var foldPlaceholderText: ThemeColor

    var bracketMatchBackground: ThemeColor
    var bracketMatchBorder: ThemeColor

    var error: ThemeColor
    var warning: ThemeColor
    var success: ThemeColor

    var popupBackground: ThemeColor
    var popupBorder: ThemeColor
    var popupSelection: ThemeColor
    var popupSelectionText: ThemeColor
    var popupLink: ThemeColor

    var minimapViewport: ThemeColor

    var tokens: [TokenKind: ThemeColor]
    /// Kinds set in a heavier weight. The face is monospaced, so layout is unaffected.
    var emphasized: Set<TokenKind>

    func color(for kind: TokenKind) -> ThemeColor {
        tokens[kind] ?? text
    }

    var font: NSFont {
        .monospacedSystemFont(ofSize: fontSize, weight: .regular)
    }

    var emphasizedFont: NSFont {
        .monospacedSystemFont(ofSize: fontSize, weight: .semibold)
    }

    var lineHeight: CGFloat {
        let natural = font.ascender - font.descender + font.leading
        return (natural * lineHeightMultiple).rounded()
    }
}
