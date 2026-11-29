import AppKit
import Observation

/// What File ▸ Open Recent lists. Each entry keeps a security-scoped bookmark, as
/// the sandbox otherwise forgets the user's permission when the app quits.
@Observable
final class RecentFiles {
    struct Entry: Codable, Equatable, Identifiable {
        var path: String
        var bookmark: Data
        var id: String { path }
        var url: URL { URL(filePath: path) }
    }

    static let shared = RecentFiles()
    static let limit = 10

    private(set) var entries: [Entry]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        entries =
            defaults.data(forKey: PreferenceKey.recentFiles)
            .flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    /// Puts a file at the top. Call while the app may still read it.
    func note(_ url: URL) {
        guard let bookmark = try? url.bookmarkData(options: .withSecurityScope) else { return }
        let entry = Entry(path: url.path, bookmark: bookmark)
        entries = Array(([entry] + entries.filter { $0.path != entry.path }).prefix(Self.limit))
        save()
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
    }

    /// Where the entry's file is now, even if it has moved; `nil` if it is gone.
    func resolve(_ entry: Entry) -> URL? {
        var stale = false
        return try? URL(
            resolvingBookmarkData: entry.bookmark,
            options: .withSecurityScope,
            bookmarkDataIsStale: &stale
        )
    }

    func remove(_ entry: Entry) {
        entries.removeAll { $0.path == entry.path }
        save()
    }

    func clear() {
        entries = []
        save()
        NSDocumentController.shared.clearRecentDocuments(nil)
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(entries), forKey: PreferenceKey.recentFiles)
    }
}
