/// Keys for values persisted in `UserDefaults`.
nonisolated enum PreferenceKey {
    static let appearance = "appearance"
    /// Columns per level of indentation in the editor.
    static let tabSize = "tabSize"
    /// Point size of the code in the editor.
    static let textSize = "editorTextSize"
    /// How the 3D viewer draws, as last chosen.
    static let renderStyle = "renderStyle"
    /// Which of the editor and viewer a window shows, as last chosen.
    static let paneLayout = "paneLayout"
    /// Path to the OpenSCAD executable or app used for diagnostics.
    static let compilerPath = "compilerPath"
    /// Security-scoped bookmark that keeps sandbox access to that path.
    static let compilerBookmark = "compilerBookmark"
    /// The assistant's model, as the user last picked it.
    static let agentModel = "agentModel"
    /// Estimated USD at which one run of the assistant stops.
    static let agentBudget = "agentBudget"
    static let agentShowsCost = "agentShowsCost"
    static let agentShowsDetails = "agentShowsDetails"
    static let agentSharesDiagnostics = "agentSharesDiagnostics"
    /// A random identity for this install.
    static let agentDeviceID = "agentDeviceID"
    /// The name last put in a drawing's title block.
    static let drawingAuthor = "drawingAuthor"
    static let recentFiles = "recentFiles"
    /// Which identity each file path has.
    static let fileIdentities = "fileIdentities"
    /// Who commits are made by.
    static let gitName = "gitName"
    static let gitEmail = "gitEmail"
    /// Logins for git remotes, by server.
    static let gitCredentials = "gitCredentials"
}
