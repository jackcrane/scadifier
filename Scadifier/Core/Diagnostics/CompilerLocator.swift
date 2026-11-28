import Foundation

/// Finds the compiler to use.
nonisolated enum CompilerLocator {
    static let environmentKey = "SCADIFIER_OPENSCAD"

    /// The OpenSCAD shipped inside the app.
    static var bundled: URL {
        Bundle.main.bundleURL.appending(path: "Contents/SharedSupport/OpenSCAD.app")
    }

    /// In order: the environment variable, the build chosen in Settings, then the
    /// bundled one. The first that can actually be run wins.
    static func locate(
        preferred: String?,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL? {
        let candidates: [String?] = [environment[environmentKey], preferred, bundled.path]
        for case let path? in candidates where !path.isEmpty {
            var url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            if url.pathExtension == "app" {
                url.append(path: "Contents/MacOS/OpenSCAD")
            }
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
                !isDirectory.boolValue, FileManager.default.isExecutableFile(atPath: url.path)
            {
                return url
            }
        }
        return nil
    }
}
