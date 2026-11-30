import Foundation
import Testing

@testable import Scadifier

/// A temporary folder to run git in, cut off from the developer's own settings,
/// logins and Trash. Removed when the last reference to it goes.
nonisolated final class GitSandbox: Sendable {
    /// Which git a test runs: the one the app would pick, and the one it ships.
    enum Git: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case installed, bundled

        var testDescription: String { rawValue }

        var installation: GitInstallation? {
            switch self {
            case .installed: GitInstallation.current
            case .bundled: GitInstallation.bundled()
            }
        }
    }

    /// Holds the project, and whatever must not be in it.
    let folder: URL
    let git: Git
    private let suite = "GitTests-\(UUID().uuidString)"

    var project: URL { folder.appending(path: "project", directoryHint: .isDirectory) }
    var trashed: URL { folder.appending(path: "trash", directoryHint: .isDirectory) }

    var settings: GitSettings { GitSettings(defaults: UserDefaults(suiteName: suite)!) }

    var repository: GitRepository { repository(at: project) }

    init(_ git: Git = .installed, identity: Bool = true) throws {
        self.git = git
        folder = FileManager.default.temporaryDirectory
            .appending(path: "git-test-\(UUID().uuidString)", directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        for name in ["project", "trash", "home"] {
            try FileManager.default.createDirectory(
                at: folder.appending(path: name),
                withIntermediateDirectories: true
            )
        }
        // The user's git takes who commits from its configuration, and the bundled
        // one from the app too.
        let configured = "[user]\n\tname = Test Person\n\temail = test@example.com\n"
        try Data((identity && git == .installed ? configured : "").utf8)
            .write(to: folder.appending(path: "gitconfig"))
        if identity, git == .bundled {
            settings.identity = .init(name: "Test Person", email: "test@example.com")
        }
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    func repository(at root: URL) -> GitRepository {
        let trashed = trashed
        return GitRepository(
            root: root,
            installation: git.installation,
            environment: [
                "HOME": folder.appending(path: "home").path,
                "XDG_CONFIG_HOME": folder.appending(path: "home").path,
                "GIT_CONFIG_GLOBAL": folder.appending(path: "gitconfig").path,
                "GIT_CONFIG_NOSYSTEM": "1",
                "NO_PROXY": "127.0.0.1",
            ],
            settings: settings,
            trash: { url in
                try FileManager.default.moveItem(
                    at: url,
                    to: trashed.appending(path: "\(UUID().uuidString)-\(url.lastPathComponent)")
                )
            }
        )
    }

    /// A repository with one commit holding `files`.
    func committed(_ files: [String: String] = ["main.scad": "cube(10);\n"]) async throws -> GitRepository {
        let repository = repository
        try await repository.initialize()
        for (path, text) in files {
            try write(text, to: path)
        }
        try await repository.commit("Initial commit")
        return repository
    }

    func write(_ text: String, to path: String, in root: URL? = nil) throws {
        let url = (root ?? project).appending(path: path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(text.utf8).write(to: url)
    }

    func read(_ path: String, in root: URL? = nil) -> String? {
        try? String(contentsOf: (root ?? project).appending(path: path), encoding: .utf8)
    }

    func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: project.appending(path: path).path)
    }

    /// An empty repository to push to, reached by its path.
    func bareRemote() async throws -> URL {
        let url = folder.appending(path: "remote.git", directoryHint: .isDirectory)
        try await run(["init", "--bare", "--initial-branch=main", url.path], in: folder)
        return url
    }

    /// Another person's copy of the remote.
    func clone(of remote: URL) async throws -> GitRepository {
        let url = folder.appending(path: "other", directoryHint: .isDirectory)
        try await run(["clone", remote.path, url.path], in: folder)
        return repository(at: url)
    }

    /// Runs git directly, for setting up what the app has no way to.
    @discardableResult
    func run(_ arguments: [String], in directory: URL? = nil) async throws -> String {
        let outcome = try await GitProcess.run(
            git.installation,
            arguments,
            in: directory ?? project,
            environment: repository.environment
        )
        guard outcome.status == 0 else { throw GitFailure.message(outcome.message) }
        return outcome.output
    }

    /// Two branches that each changed the same line of `main.scad`, with `main`
    /// checked out and `idea` ready to merge into it.
    func diverged(ours: String = "cube(20);\n", theirs: String = "cube(30);\n") async throws
        -> GitRepository
    {
        let repository = try await committed()
        try await repository.createBranch("idea")
        try write(theirs, to: "main.scad")
        try await repository.commit("Theirs")
        try await repository.switchBranch(.init(name: "main", isRemote: false))
        try write(ours, to: "main.scad")
        try await repository.commit("Ours")
        return repository
    }
}
