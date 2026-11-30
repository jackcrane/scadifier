import AppKit

/// Every color of the 3D viewer. The model's own colors come from the program.
nonisolated struct ViewerTheme: Sendable, Equatable {
    var background: ThemeColor
    var grid: ThemeColor
    var gridMajor: ThemeColor
    var axisX: ThemeColor
    var axisY: ThemeColor
    var axisZ: ThemeColor
    /// Lines seen through see-through surfaces.
    var edge: ThemeColor
    /// Lines on top of lit surfaces.
    var surfaceEdge: ThemeColor
    /// The model's surfaces when overhangs are marked, and the marks.
    var printable: ThemeColor
    var overhang: ThemeColor

    /// Sits beside the editor's Xcode-matched colors, on the same background.
    static let scadifier = ViewerTheme(
        background: EditorTheme.scadifier.background,
        grid: ThemeColor(0x000000, 0xFFFFFF, alpha: (0.07, 0.07)),
        gridMajor: ThemeColor(0x000000, 0xFFFFFF, alpha: (0.16, 0.16)),
        axisX: ThemeColor(0xD12F1B, 0xFF6B5E),
        axisY: ThemeColor(0x2E8B3A, 0x62C45B),
        axisZ: ThemeColor(0x1C6BD6, 0x5DA9FF),
        edge: ThemeColor(0x1D1D1F, 0xE4E4E9),
        surfaceEdge: ThemeColor(0x2B2B2F, 0x161619),
        printable: ThemeColor(0xB4BAC4, 0xA2A8B4),
        overhang: ThemeColor(0xE5484D, 0xFF6369)
    )
}
