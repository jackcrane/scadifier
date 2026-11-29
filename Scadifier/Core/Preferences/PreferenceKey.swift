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
    /// The assistant's model and thinking setting, as last chosen.
    static let agentModel = "agentModel"
    static let agentThinking = "agentThinking"
    /// Estimated USD at which one run of the assistant stops.
    static let agentBudget = "agentBudget"
    static let agentShowsCost = "agentShowsCost"
    static let agentShowsDetails = "agentShowsDetails"
    /// Whether the user has seen where conversations are stored.
    static let agentSawNotice = "agentSawNotice"
    /// A random identity for this install.
    static let agentDeviceID = "agentDeviceID"
}
