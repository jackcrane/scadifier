import Foundation
import Testing

/// Fails a test that runs too long, instead of letting it hang.
///
/// Swift Testing's own limit counts in whole minutes, and cannot stop a test stuck
/// on the main thread (a mouse-tracking loop, say). So a timer on another thread
/// ends the test process; `xcodebuild` reports that test as failed and carries on
/// with the rest.
///
/// Run tests one at a time (`-parallel-testing-enabled NO`, as `make test` does):
/// otherwise each is charged for the others' work, and one timeout takes the tests
/// running beside it down too.
nonisolated struct QuickTrait: TestTrait, SuiteTrait, TestScoping {
    var limit: Duration
    let isRecursive = true
    private let id = UUID()

    init(limit: Duration) {
        self.limit = limit
    }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> QuickTrait? {
        // Around each case only, not around the suite as a whole. The innermost
        // limit wins, so a slow test can allow itself longer than its suite.
        let innermost = test.traits.compactMap { $0 as? QuickTrait }.last
        return testCase != nil && innermost?.id == id ? self : nil
    }

    @concurrent
    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @concurrent @Sendable () async throws -> Void
    ) async throws {
        let name = test.name
        let limit = limit
        let watchdog = DispatchSource.makeTimerSource(queue: .global(qos: .userInteractive))
        let seconds =
            Double(limit.components.seconds) + Double(limit.components.attoseconds) / 1e18
        watchdog.schedule(deadline: .now() + seconds)
        watchdog.setEventHandler {
            FileHandle.standardError.write(
                Data("\nTIME LIMIT: \(name) ran longer than \(limit)\n".utf8)
            )
            _exit(1)
        }
        watchdog.resume()
        defer { watchdog.cancel() }
        try await function()
    }
}

nonisolated extension Trait where Self == QuickTrait {
    /// Half a second unless a test states why it needs longer.
    static var quick: QuickTrait { QuickTrait(limit: .milliseconds(500)) }
    static func quick(_ limit: Duration) -> QuickTrait { QuickTrait(limit: limit) }
}
