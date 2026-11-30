import Foundation
import Testing

@testable import Scadifier

/// Moving out of the sandbox must not lose logins, recent files or conversations.
@Suite(.quick(.seconds(5)))
struct SandboxMigrationTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let domain = "MigrationTests-\(UUID().uuidString)"
    private var library: URL { folder.appending(path: "container") }
    private var support: URL { folder.appending(path: "support") }
    private var conversation: String { "Scadifier/Agent/thread.json" }

    private func old() throws {
        let files = FileManager.default
        try files.createDirectory(
            at: library.appending(path: "Preferences"),
            withIntermediateDirectories: true
        )
        try files.createDirectory(
            at: library.appending(path: "Application Support/Scadifier/Agent"),
            withIntermediateDirectories: true
        )
        try files.createDirectory(at: support, withIntermediateDirectories: true)
        let preferences: NSDictionary = ["login": "token", "appearance": "dark"]
        try preferences.write(to: library.appending(path: "Preferences/\(domain).plist"))
        try Data("old".utf8).write(to: library.appending(path: "Application Support/\(conversation)"))
    }

    private func migrate(_ defaults: UserDefaults) {
        SandboxMigration.run(from: library, to: support, domain: domain, defaults: defaults)
    }

    @Test func bringsOverPreferencesAndConversationsOnce() throws {
        try old()
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer {
            defaults.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(at: folder)
        }
        defaults.set("light", forKey: "appearance")
        migrate(defaults)
        #expect(defaults.string(forKey: "login") == "token")
        // What was set since is newer.
        #expect(defaults.string(forKey: "appearance") == "light")
        let copied = support.appending(path: conversation)
        #expect(try String(contentsOf: copied, encoding: .utf8) == "old")
        #expect(
            FileManager.default.fileExists(
                atPath: library.appending(path: "Application Support/\(conversation)").path
            )
        )
        // A login removed since stays removed.
        defaults.removeObject(forKey: "login")
        migrate(defaults)
        #expect(defaults.string(forKey: "login") == nil)
    }

    /// A recent file's bookmark from a sandboxed build need not resolve any more.
    @Test func stillOpensARecentFileWhoseBookmarkNoLongerResolves() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "part.scad")
        try Data().write(to: file)
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer {
            defaults.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(at: folder)
        }
        let recents = RecentFiles(defaults: defaults)
        func entry(_ url: URL) -> RecentFiles.Entry {
            .init(path: url.path, bookmark: Data("stale".utf8))
        }
        #expect(recents.resolve(entry(file))?.path == file.path)
        #expect(recents.resolve(entry(folder.appending(path: "gone.scad"))) == nil)
    }

    @Test func doesNothingHarmfulWithNothingToBring() throws {
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        migrate(defaults)
        #expect(!FileManager.default.fileExists(atPath: support.path))
    }
}
