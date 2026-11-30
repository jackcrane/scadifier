import Foundation

/// One run of an `openscad` executable with the program on standard input.
nonisolated struct OpenSCADProcess: Sendable {
    struct Outcome: Sendable {
        /// What the compiler printed on standard error.
        var log: String
        var status: Int32
        var timedOut: Bool
    }

    var executable: URL
    var timeout: Duration

    /// The sandbox grants a file opened on its own, not the folder around it, and
    /// OpenSCAD fails outright when started in a folder it may not read.
    static func canRead(_ directory: URL) -> Bool {
        guard let stream = opendir(directory.path) else { return false }
        closedir(stream)
        return true
    }

    /// Throws `CancellationError`, stopping the process, if the task is cancelled.
    @concurrent
    func run(_ arguments: [String], source: String, directory: URL?) async throws -> Outcome {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL =
            directory.flatMap { Self.canRead($0) ? $0 : nil } ?? FileManager.default.temporaryDirectory

        let input = Pipe()
        let errors = Pipe()
        process.standardInput = input
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        // Not `waitUntilExit()`: on a background queue it can miss the exit and never return.
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }

        let run = RunningProcess(process)
        let output: Data = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try run.start()
            let deadline = Task {
                try await Task.sleep(for: timeout)
                run.stop(timedOut: true)
            }
            defer { deadline.cancel() }
            // Feed and drain on separate threads so neither pipe can fill and stall.
            DispatchQueue.global(qos: .utility).async {
                let handle = input.fileHandleForWriting
                // Report a closed pipe as an error instead of raising SIGPIPE.
                _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
                try? handle.write(contentsOf: Data(source.utf8))
                try? handle.close()
            }
            return await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    var collected = Data()
                    let handle = errors.fileHandleForReading
                    while let chunk = try? handle.read(upToCount: 65_536), !chunk.isEmpty {
                        // Keep draining after the cap so the process can finish.
                        if collected.count < 1_000_000 { collected.append(chunk) }
                    }
                    exited.wait()
                    continuation.resume(returning: collected)
                }
            }
        } onCancel: {
            run.stop()
        }
        try Task.checkCancellation()

        return Outcome(
            log: String(decoding: output, as: UTF8.self),
            status: process.terminationStatus,
            timedOut: run.timedOut
        )
    }
}

/// Guards a `Process` so cancellation and the timeout can stop it safely.
nonisolated private final class RunningProcess: @unchecked Sendable {
    private let process: Process
    private let lock = NSLock()
    private var started = false
    private var cancelled = false
    private(set) var timedOut = false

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

    func stop(timedOut expired: Bool = false) {
        lock.withLock {
            if expired, started, process.isRunning { timedOut = true }
            cancelled = true
            if started, process.isRunning {
                process.terminate()
                // One that does not stop when asked is made to.
                let process = process
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) { [weak self] in
                    self?.forceStop(process.processIdentifier)
                }
            }
        }
    }

    private func forceStop(_ id: pid_t) {
        lock.withLock {
            if process.isRunning { kill(id, SIGKILL) }
        }
    }
}
