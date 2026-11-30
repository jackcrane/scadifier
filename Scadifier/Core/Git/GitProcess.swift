import Foundation

/// One run of git.
nonisolated struct GitProcess: Sendable {
    struct Outcome: Sendable {
        var output: String
        var errors: String
        var status: Int32

        /// What it said, wherever it said it.
        var message: String {
            [errors, output].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }.joined(separator: "\n")
        }
    }

    private static let maximumBytes = 4_000_000

    static var isAvailable: Bool { GitInstallation.current != nil }

    /// What git is run with: the user's own environment, less anything that would
    /// point it elsewhere or stop it to ask a question.
    private static func environment(for git: GitInstallation, in directory: URL) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        var path = GitInstallation.searchPath + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        if git.isBundled {
            let folder = git.executable.deletingLastPathComponent().path
            path.insert(folder, at: 0)
            environment["GIT_EXEC_PATH"] = folder
            environment["GIT_CONFIG_NOSYSTEM"] = "1"
        }
        environment["PATH"] = path.joined(separator: ":")
        // Messages are read by the app.
        environment["LC_ALL"] = "en_US.UTF-8"
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["SSH_ASKPASS_REQUIRE"] = "never"
        environment["GIT_OPTIONAL_LOCKS"] = "0"
        environment["GIT_EDITOR"] = "true"
        environment["GIT_PAGER"] = "cat"
        // A repository further up is not this project's.
        environment["GIT_CEILING_DIRECTORIES"] = directory.deletingLastPathComponent().path
        return environment
    }

    /// Throws `CancellationError`, stopping git, if the task is cancelled.
    @concurrent
    static func run(
        _ installation: GitInstallation? = .current,
        _ arguments: [String],
        in directory: URL,
        environment: [String: String] = [:],
        timeout: Duration = .seconds(60)
    ) async throws -> Outcome {
        guard let git = installation else { throw GitFailure.unavailable }
        let process = Process()
        process.executableURL = git.executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = Self.environment(for: git, in: directory).merging(environment) { $1 }

        let output = Pipe()
        let errors = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }

        let running = Running(process)
        let collected: (Data, Data) = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try running.start()
            let deadline = Task {
                try await Task.sleep(for: timeout)
                running.stop()
            }
            defer { deadline.cancel() }
            // Drained apart, so that neither pipe can fill and stall.
            async let first = drain(output.fileHandleForReading)
            async let second = drain(errors.fileHandleForReading)
            let both = await (first, second)
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    exited.wait()
                    continuation.resume()
                }
            }
            return both
        } onCancel: {
            running.stop()
        }
        try Task.checkCancellation()
        return Outcome(
            output: String(decoding: collected.0, as: UTF8.self),
            errors: String(decoding: collected.1, as: UTF8.self),
            status: process.terminationStatus
        )
    }

    private static func drain(_ handle: FileHandle) async -> Data {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                var collected = Data()
                while let chunk = try? handle.read(upToCount: 65_536), !chunk.isEmpty {
                    // Keep draining after the cap so git can finish.
                    if collected.count < maximumBytes { collected.append(chunk) }
                }
                continuation.resume(returning: collected)
            }
        }
    }

    /// Guards a `Process` so cancellation and the timeout can stop it safely.
    private final class Running: @unchecked Sendable {
        private let process: Process
        private let lock = NSLock()
        private var started = false
        private var cancelled = false

        init(_ process: Process) {
            self.process = process
        }

        func start() throws {
            try lock.withLock {
                if cancelled { throw CancellationError() }
                try process.run()
                started = true
            }
        }

        func stop() {
            lock.withLock {
                cancelled = true
                if started, process.isRunning { process.terminate() }
            }
        }
    }
}
