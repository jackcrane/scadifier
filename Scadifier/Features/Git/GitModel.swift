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
    /// Goes up with every reading, as files may differ with the state unchanged.
    private(set) var generation = 0
    /// The commit message being written.
    var message = ""
    /// The message put there for a merge, to be taken away again after it.
    @ObservationIgnored private var suggestion: String?
    /// Every file the merge under way has had a conflict in, settled or not.
    private(set) var conflictFiles: [String] = []
    /// Choices made in a conflicted file but not yet saved, by its path.
    var drafts: [String: GitConflictDraft] = [:]

    @ObservationIgnored private var last: Task<Void, Never>?
    @ObservationIgnored private var waiting = 0
    @ObservationIgnored private var reading = 0

    convenience init(root: URL) {
        self.init(repository: GitRepository(root: root))
    }

    init(repository: GitRepository) {
        self.repository = repository
    }

    var snapshot: GitSnapshot? {
        if case .ready(let snapshot) = state { snapshot } else { nil }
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
        guard this == reading else { return }
        generation += 1
        guard read != state else { return }
        state = read
        if let snapshot {
            follow(snapshot)
        }
    }

    private func follow(_ snapshot: GitSnapshot) {
        guard case .merge(let source) = snapshot.operation else {
            if message == suggestion { message = "" }
            suggestion = nil
            conflictFiles = []
            drafts = [:]
            return
        }
        if suggestion == nil {
            let proposed = "Merge \(source)"
            suggestion = proposed
            if message.isEmpty { message = proposed }
        }
        for change in snapshot.conflicts where !conflictFiles.contains(change.path) {
            conflictFiles.append(change.path)
        }
    }

    /// Fetches in the background, so that commits waiting on the remote are known of.
    /// A failure says nothing: Fetch reports it when asked for.
    func fetchQuietly() async {
        guard !isBusy, snapshot?.remote != nil else { return }
        // Not through `perform`: a slow server is not to hold up a commit.
        try? await repository.fetch(quietly: true)
        await refresh()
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
