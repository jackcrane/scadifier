import AppKit

/// Hands a window's model to Bambu Studio for 3D printing. Its URL scheme only
/// downloads from the web, so the app is given a file to open instead.
enum BambuStudio {
    static var application: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.bambulab.bambu-studio")
    }

    /// Builds an STL of the current text, saved or not, and opens it in Bambu Studio.
    static func open(_ tab: DocumentTab) async throws {
        guard let application else {
            throw CompilerFailure(errorDescription: "Bambu Studio is not installed.")
        }
        guard let backend = tab.viewer.backend as? OpenSCADBackend else {
            throw CompilerFailure(errorDescription: "There is no compiler to build the model with.")
        }
        // A folder of its own, so the file can carry the part's name. It is left in
        // place for Bambu Studio to read, and cleared with the temporary files.
        let folder = FileManager.default.temporaryDirectory.appending(path: "print-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let part = (tab.name as NSString).deletingPathExtension
        let file = folder.appending(path: "\(part).stl")
        try await backend.exportSTL(source: tab.viewer.source(), directory: tab.viewer.directory, to: file)
        try Task.checkCancellation()
        try await NSWorkspace.shared.open(
            [file],
            withApplicationAt: application,
            configuration: NSWorkspace.OpenConfiguration()
        )
    }
}
