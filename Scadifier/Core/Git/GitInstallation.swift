import Foundation

/// The git the app runs: the user's own if they have one, which knows their name,
/// logins and settings, or else the one inside the app.
nonisolated struct GitInstallation: Sendable, Equatable {
    var executable: URL
    var isBundled: Bool

    /// How to say who commits, where the app is not to.
    static let identityCommands = """
        git config --global user.name "Your Name"
        git config --global user.email "you@example.com"
        """

    /// A setting of the user's, outside any repository.
    func globalSetting(_ key: String, environment: [String: String] = [:]) async -> String? {
        let outcome = try? await GitProcess.run(
            self,
            ["config", "--global", "--includes", "--get", key],
            in: FileManager.default.homeDirectoryForCurrentUser,
            environment: environment
        )
        guard let outcome, outcome.status == 0 else { return nil }
        return outcome.output.trimmingCharacters(in: .newlines)
    }

    /// Found once, the first time it is asked for.
    static let current: GitInstallation? = installed() ?? bundled()

    /// GitHub's command line tool, whose login git can borrow.
    static let gh: URL? = searchPath.map { URL(filePath: $0).appending(path: "gh") }
        .first { FileManager.default.isExecutableFile(atPath: $0.path) }

    /// Where tools are commonly installed. An app opened from the Finder does not
    /// have the shell's `PATH`.
    static var searchPath: [String] {
        [
            "/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin",
            NSHomeDirectory() + "/.nix-profile/bin",
        ]
    }

    /// The oldest with every option the app uses.
    private static let oldest = (2, 31)

    private static func installed() -> GitInstallation? {
        // Not `/usr/bin/git`: without developer tools it only offers to install them.
        let developer = [
            "/var/db/xcode_select_link", "/Library/Developer/CommandLineTools",
            "/Applications/Xcode.app/Contents/Developer",
        ]
        return (searchPath + developer.map { $0 + "/usr/bin" })
            .map { URL(filePath: $0).appending(path: "git") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) && isRecent($0) }
            .map { GitInstallation(executable: $0, isBundled: false) }
    }

    static func bundled() -> GitInstallation? {
        let url = Bundle.main.bundleURL.appending(path: "Contents/SharedSupport/Git/git")
        guard FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
        return GitInstallation(executable: url, isBundled: true)
    }

    private static func isRecent(_ executable: URL) -> Bool {
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--version"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        let data = (try? output.fileHandleForReading.readToEnd()) ?? Data()
        // "git version 2.50.1 (Apple Git-155)"
        let words = String(decoding: data, as: UTF8.self).split(separator: " ")
        guard words.count > 2 else { return false }
        let numbers = words[2].split(separator: ".").compactMap { Int($0) }
        return numbers.count > 1 && (numbers[0], numbers[1]) >= oldest
    }
}
