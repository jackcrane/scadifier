import Foundation

/// One run of the bundled git.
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

    /// Where the app keeps its git: the binaries side by side, as git expects its
    /// helpers to be.
    static var installation: URL {
        Bundle.main.bundleURL.appending(path: "Contents/SharedSupport/Git")
    }

    static var isAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: installation.appending(path: "git").path)
    }

    /// Throws `CancellationError`, stopping git, if the task is cancelled.
    @concurrent
    static func run(
        _ arguments: [String],
        in directory: URL,
        environment: [String: String] = [:],
        timeout: Duration = .seconds(60)
    ) async throws -> Outcome {
        guard isAvailable else { throw GitFailure.unavailable }
        let process = Process()
        process.executableURL = installation.appending(path: "git")
        process.arguments = arguments
        process.currentDirectoryURL = directory
        // Nothing of the user's shell or of any git they installed.
        process.environment = [
            "HOME": NSHomeDirectory(),
            "TMPDIR": NSTemporaryDirectory(),
            "PATH": "\(installation.path):/usr/bin:/bin",
            "LC_ALL": "en_US.UTF-8",
            "GIT_EXEC_PATH": installation.path,
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_TERMINAL_PROMPT": "0",
            "GIT_OPTIONAL_LOCKS": "0",
            "GIT_EDITOR": "true",
            "GIT_PAGER": "cat",
            "GIT_ALLOW_PROTOCOL": "https:http:file",
            // The sandbox has nothing for us above the project, and it is not ours.
            "GIT_CEILING_DIRECTORIES": directory.deletingLastPathComponent().path,
        ].merging(environment) { $1 }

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
