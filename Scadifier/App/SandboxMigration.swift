import Foundation

/// Brings over what earlier builds, which were sandboxed, kept in their container:
/// preferences, with the login and recent files among them, and conversations.
enum SandboxMigration {
    private static let done = "migratedFromSandbox"

    /// To be run before anything reads preferences. The old copies are left alone.
    static func run(defaults: UserDefaults = .standard) {
        guard let identifier = Bundle.main.bundleIdentifier else { return }
        let library = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Containers/\(identifier)/Data/Library")
        run(
            from: library,
            to: .applicationSupportDirectory,
            domain: identifier,
            defaults: defaults
        )
    }

    /// `library` is the container's, `support` where Application Support now is, and
    /// `domain` the preferences' name.
    static func run(from library: URL, to support: URL, domain identifier: String, defaults: UserDefaults) {
        guard !defaults.bool(forKey: done) else { return }
        let files = FileManager.default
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
        let destination = support.appending(path: "Scadifier")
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
