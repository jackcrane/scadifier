import Foundation

/// Brings over what earlier builds, which were sandboxed, kept in their container:
/// preferences, with the login and recent files among them, and conversations.
enum SandboxMigration {
    private static let done = "migratedFromSandbox"

    /// To be run before anything reads preferences. The old copies are left alone.
    static func run(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: done), let identifier = Bundle.main.bundleIdentifier else { return }
        let files = FileManager.default
        let library = files.homeDirectoryForCurrentUser
            .appending(path: "Library/Containers/\(identifier)/Data/Library")
        let preferences = library.appending(path: "Preferences/\(identifier).plist")
        if files.fileExists(atPath: preferences.path) {
            // Left for the next launch if it cannot be read now.
            guard let old = NSDictionary(contentsOf: preferences) as? [String: Any] else { return }
            // Whatever has been set since wins.
            let current = defaults.persistentDomain(forName: identifier) ?? [:]
            for (key, value) in old where current[key] == nil {
                defaults.set(value, forKey: key)
            }
        }
        let conversations = library.appending(path: "Application Support/Scadifier")
        let destination = URL.applicationSupportDirectory.appending(path: "Scadifier")
        if files.fileExists(atPath: conversations.path), !files.fileExists(atPath: destination.path) {
            do {
                try files.copyItem(at: conversations, to: destination)
            } catch {
                return
            }
        }
        defaults.set(true, forKey: done)
    }
}
