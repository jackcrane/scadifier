import Foundation

/// The compiler chosen in Settings, with the sandbox access needed to run it.
enum CompilerAccess {
    private static var accessed: URL?

    static func backend(defaults: UserDefaults = .standard) -> (any CompilerBackend & ModelBackend)? {
        if let bookmark = defaults.data(forKey: PreferenceKey.compilerBookmark) {
            var stale = false
            if let url = try? URL(
                resolvingBookmarkData: bookmark,
                options: .withSecurityScope,
                bookmarkDataIsStale: &stale
            ),
                url != accessed
            {
                accessed?.stopAccessingSecurityScopedResource()
                accessed = url.startAccessingSecurityScopedResource() ? url : nil
            }
        }
        let preferred = defaults.string(forKey: PreferenceKey.compilerPath)
        return CompilerLocator.locate(preferred: preferred).map { OpenSCADBackend(executable: $0) }
    }

    static func choose(_ url: URL, defaults: UserDefaults = .standard) {
        let bookmark = try? url.bookmarkData(options: .withSecurityScope)
        defaults.set(bookmark, forKey: PreferenceKey.compilerBookmark)
        defaults.set(url.path, forKey: PreferenceKey.compilerPath)
    }

    static func reset(defaults: UserDefaults = .standard) {
        accessed?.stopAccessingSecurityScopedResource()
        accessed = nil
        defaults.removeObject(forKey: PreferenceKey.compilerBookmark)
        defaults.removeObject(forKey: PreferenceKey.compilerPath)
    }
}
