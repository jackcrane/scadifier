import Foundation

/// A lasting name for each file, which a conversation keeps to say which file it
/// is about. A file saved for the first time keeps the name its tab had.
struct FileIdentity {
    var defaults = UserDefaults.standard

    static func new() -> String { UUID().uuidString.lowercased() }

    private var known: [String: String] {
        defaults.dictionary(forKey: PreferenceKey.fileIdentities) as? [String: String] ?? [:]
    }

    /// The same file however its path is written.
    static func path(of url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    /// The file's name, made up the first time it is asked for.
    func id(for url: URL) -> String {
        if let id = known[Self.path(of: url)] { return id }
        let id = Self.new()
        assign(id, to: url)
        return id
    }

    /// So that another file made at the same path later is not taken for this one.
    func forget(_ url: URL) {
        var all = known
        all[Self.path(of: url)] = nil
        defaults.set(all, forKey: PreferenceKey.fileIdentities)
    }

    func assign(_ id: String, to url: URL) {
        var all = known
        all[Self.path(of: url)] = id
        defaults.set(all, forKey: PreferenceKey.fileIdentities)
    }
}
