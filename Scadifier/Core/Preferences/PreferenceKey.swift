/// Keys for values persisted in `UserDefaults`.
enum PreferenceKey {
    static let appearance = "appearance"
    /// Columns per level of indentation in the editor.
    static let tabSize = "tabSize"
    /// How the 3D viewer draws, as last chosen.
    static let renderStyle = "renderStyle"
    /// Path to the OpenSCAD executable or app used for diagnostics.
    static let compilerPath = "compilerPath"
    /// Security-scoped bookmark that keeps sandbox access to that path.
    static let compilerBookmark = "compilerBookmark"
}
