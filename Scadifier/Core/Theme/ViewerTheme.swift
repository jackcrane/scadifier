import AppKit

/// Every color of the 3D viewer. The model's own colors come from the program.
nonisolated struct ViewerTheme: Sendable, Equatable {
    var background: ThemeColor
    var grid: ThemeColor
    var gridMajor: ThemeColor
    var axisX: ThemeColor
    var axisY: ThemeColor
    var axisZ: ThemeColor

    /// Sits beside the editor's Xcode-matched colors.
    static let scadifier = ViewerTheme(
        background: ThemeColor(0xF4F4F6, 0x292A30),
        grid: ThemeColor(0x000000, 0xFFFFFF, alpha: (0.07, 0.07)),
        gridMajor: ThemeColor(0x000000, 0xFFFFFF, alpha: (0.16, 0.16)),
        axisX: ThemeColor(0xD12F1B, 0xFF6B5E),
        axisY: ThemeColor(0x2E8B3A, 0x62C45B),
        axisZ: ThemeColor(0x1C6BD6, 0x5DA9FF)
    )
}
