import Foundation
import Observation

/// A project's repository as a window shows it. Everything that changes it goes
/// through here, one thing at a time.
@Observable
final class GitModel {
    enum State: Equatable {
        case loading
        /// The build has no git in it.
        case unavailable
        case noRepository
        case ready(GitSnapshot)
        case failed(String)
    }

    let repository: GitRepository
    private(set) var state = State.loading
    private(set) var isBusy = false
    /// The commit message being written.
    var message = ""
    /// Changed files the next commit is to leave out.
    var excluded: Set<String> = []

    @ObservationIgnored private var last: Task<Void, Never>?
    @ObservationIgnored private var waiting = 0
    @ObservationIgnored private var reading = 0

    init(root: URL) {
        repository = GitRepository(root: root)
    }

    var snapshot: GitSnapshot? {
        if case .ready(let snapshot) = state { snapshot } else { nil }
    }

    /// Whether the next commit takes the changes at `path`.
    subscript(includes path: String) -> Bool {
        get { !excluded.contains(path) }
        set {
            if newValue {
                excluded.remove(path)
            } else {
                excluded.insert(path)
            }
        }
    }

    /// Reads the repository again. A later call's answer wins over an earlier one's.
    func refresh() async {
        reading += 1
        let this = reading
        let read: State
        if !GitProcess.isAvailable {
            read = .unavailable
        } else if !repository.exists {
            read = .noRepository
        } else {
            do {
                read = .ready(try await repository.snapshot())
            } catch {
                read = .failed(error.localizedDescription)
            }
        }
        guard this == reading, read != state else { return }
        state = read
        if let snapshot { excluded.formIntersection(snapshot.changes.map(\.path)) }
    }

    /// Does something to the repository, after whatever is already being done to it,
    /// and reads it again.
    func perform<T: Sendable>(
        _ operation: @escaping @Sendable (GitRepository) async throws -> T
    ) async throws -> T {
        let previous = last
        let repository = repository
        let task = Task {
            await previous?.value
            try Task.checkCancellation()
            return try await operation(repository)
        }
        last = Task { _ = await task.result }
        waiting += 1
        isBusy = true
        let result = await withTaskCancellationHandler {
            await task.result
        } onCancel: {
            task.cancel()
        }
        waiting -= 1
        isBusy = waiting > 0
        await refresh()
        return try result.get()
    }
}
