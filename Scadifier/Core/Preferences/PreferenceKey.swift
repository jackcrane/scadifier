/// Keys for values persisted in `UserDefaults`.
enum PreferenceKey {
    static let appearance = "appearance"
    /// Path to the OpenSCAD executable or app used for diagnostics.
    static let compilerPath = "compilerPath"
    /// Security-scoped bookmark that keeps sandbox access to that path.
    static let compilerBookmark = "compilerBookmark"
}
