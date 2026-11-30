import AppKit
import Observation

/// What File ▸ Open Recent and the welcome window list: project folders, and the
/// files that are in none of them. Each entry keeps a security-scoped bookmark, as
/// the sandbox otherwise forgets the user's permission when the app quits.
@Observable
final class RecentFiles {
    struct Entry: Codable, Equatable, Identifiable {
        var path: String
        var bookmark: Data
        /// `nil` in lists saved before it was kept.
        var isDirectory: Bool?
        var id: String { path }
        var url: URL { URL(filePath: path) }
        var isFolder: Bool { isDirectory ?? (url.pathExtension.lowercased() != "scad") }
    }

    static let shared = RecentFiles()
    static let limit = 20

    private(set) var entries: [Entry]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        entries = Self.collapsed(
            defaults.data(forKey: PreferenceKey.recentFiles)
                .flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
        )
    }

    /// The list with whatever is inside a listed folder standing as that folder,
    /// the outermost one, in the place of the latest of them.
    static func collapsed(_ entries: [Entry]) -> [Entry] {
        let folders = entries.filter(\.isFolder)
            .map { (entry: $0, path: FileIdentity.path(of: $0.url)) }
            // Outermost first.
            .sorted { $0.path.count < $1.path.count }
        var listed: Set<String> = []
        return entries.compactMap { entry in
            let path = FileIdentity.path(of: entry.url)
            let shown = folders.first { ProjectReferences.covers($0.path, path) }?.entry ?? entry
            return listed.insert(shown.path).inserted ? shown : nil
        }
    }

    /// Puts a file or folder, or the project it is part of, at the top. Call while
    /// the app may still read it.
    func note(_ url: URL) {
        guard let bookmark = try? url.bookmarkData(options: .withSecurityScope) else { return }
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory
        let entry = Entry(path: url.path, bookmark: bookmark, isDirectory: isDirectory)
        entries = Array(
            Self.collapsed([entry] + entries.filter { $0.path != entry.path }).prefix(Self.limit)
        )
        save()
        // The Dock's list is told the same thing.
        if let shown = entries.first {
            NSDocumentController.shared.noteNewRecentDocumentURL(shown.url)
        }
    }

    /// Where the entry's file is now, even if it has moved; `nil` if it is gone.
    func resolve(_ entry: Entry) -> URL? {
        var stale = false
        let resolved = try? URL(
            resolvingBookmarkData: entry.bookmark,
            options: .withSecurityScope,
            bookmarkDataIsStale: &stale
        )
        // A bookmark made by a sandboxed build may not resolve any more.
        return resolved ?? (FileManager.default.fileExists(atPath: entry.path) ? entry.url : nil)
    }

    func forget(path: String) {
        entries.removeAll { $0.path == path }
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
