import Foundation

/// The point size of the code in the editor.
nonisolated enum TextSize {
    static let standard = Int(EditorTheme.scadifier.fontSize)
    static let range = 8...32

    static func clamped(_ size: Int) -> Int {
        min(range.upperBound, max(range.lowerBound, size))
    }

    /// Makes the stored size `points` larger, or smaller if negative.
    @MainActor
    static func change(by points: Int, in defaults: UserDefaults = .standard) {
        let stored = defaults.object(forKey: PreferenceKey.textSize) as? Int ?? standard
        defaults.set(clamped(clamped(stored) + points), forKey: PreferenceKey.textSize)
    }
}
