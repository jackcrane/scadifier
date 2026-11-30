import Foundation
import Network
import Synchronization
import Testing

@testable import Scadifier

/// Remotes, reached by path so that nothing leaves the Mac.
@Suite(.quick(.seconds(30)))
struct GitRemoteTests {
    /// A project pushed to a new remote.
    private func pushed(_ sandbox: GitSandbox) async throws -> (GitRepository, URL) {
        let repository = try await sandbox.committed()
        let remote = try await sandbox.bareRemote()
        try await repository.addRemote(url: remote.path)
        try await repository.push()
        return (repository, remote)
    }

    @Test(arguments: GitSandbox.Git.allCases)
    func keepsOneRemoteNamedRemote(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        let repository = try await sandbox.committed()
        try await repository.addRemote(url: "https://example.com/a.git")
        #expect(
            try await repository.snapshot().remotes == [
                .init(name: "remote", url: "https://example.com/a.git")
            ]
        )
        await #expect(throws: GitFailure.self) {
            try await repository.addRemote(url: "https://example.com/b.git")
        }
        try await repository.setRemote(url: "git@github.com:me/part.git")
        #expect(try await repository.snapshot().remote?.url == "git@github.com:me/part.git")
        try await repository.removeRemote()
        #expect(try await repository.snapshot().remotes.isEmpty)
    }

    @Test func usesARemoteThatCameByAnotherName() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed()
        let remote = try await sandbox.bareRemote()
        try await sandbox.run(["remote", "add", "origin", remote.path])
        try await repository.push()
        try await repository.fetch()
        #expect(try await repository.snapshot().upstream == "origin/main")
        await #expect(throws: GitFailure.self) { try await repository.addRemote(url: remote.path) }
    }

    @Test(arguments: [
        "ext::sh -c touch%20x", "-oProxyCommand=touch x", "transport::address", "git://example.com/a",
        "not an address", "",
    ])
    func refusesAddressesThatCouldRunPrograms(url: String) async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed()
        await #expect(throws: GitFailure.self) { try await repository.addRemote(url: url) }
        #expect(try await repository.snapshot().remotes.isEmpty)
    }

    @Test func saysSoWithNoRemote() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed()
        await #expect(throws: GitFailure.self) { try await repository.push() }
        await #expect(throws: GitFailure.self) { _ = try await repository.pull() }
        await #expect(throws: GitFailure.self) { try await repository.fetch() }
    }

    @Test(arguments: GitSandbox.Git.allCases)
    func countsWhatEachSideIsMissing(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        let (repository, remote) = try await pushed(sandbox)
        var snapshot = try await repository.snapshot()
        #expect(snapshot.upstream == "remote/main")
        #expect((snapshot.ahead, snapshot.behind) == (0, 0))

        let other = try await sandbox.clone(of: remote)
        try sandbox.write("theirs\n", to: "theirs.scad", in: other.root)
        try await other.commit("Theirs")
        try await other.push()
        try sandbox.write("mine\n", to: "mine.scad")
        try await repository.commit("Mine")
        try await repository.fetch(quietly: true)
        snapshot = try await repository.snapshot()
        #expect((snapshot.ahead, snapshot.behind) == (1, 1))

        await #expect(throws: GitFailure.self) { try await repository.push() }
        #expect(try await repository.pull() == .merged)
        try await repository.push()
        snapshot = try await repository.snapshot()
        #expect((snapshot.ahead, snapshot.behind) == (0, 0))
        #expect(sandbox.exists("theirs.scad"))
    }

    /// What turns Commit into Sync for a branch not yet on the remote.
    @Test func countsUnpushedCommitsOfABranchTheRemoteLacks() async throws {
        let sandbox = try GitSandbox()
        let (repository, _) = try await pushed(sandbox)
        try await repository.createBranch("idea")
        #expect(try await repository.snapshot().ahead == 0)
        try sandbox.write("x\n", to: "x.scad")
        try await repository.commit("X")
        let snapshot = try await repository.snapshot()
        #expect(snapshot.upstream == nil)
        #expect(snapshot.ahead == 1)
        try await repository.push()
        #expect(try await repository.snapshot().upstream == "remote/idea")
    }

    @Test(arguments: GitSandbox.Git.allCases)
    func pullsIntoConflictNamingTheRemote(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        let (repository, remote) = try await pushed(sandbox)
        let other = try await sandbox.clone(of: remote)
        try sandbox.write("theirs\n", to: "main.scad", in: other.root)
        try await other.commit("Theirs")
        try await other.push()
        try sandbox.write("mine\n", to: "main.scad")
        try await repository.commit("Mine")
        #expect(try await repository.pull() == .conflicts(["main.scad"]))
        #expect(try await repository.snapshot().operation == .merge(source: "remote"))
    }

    @Test func switchesToARemotesBranchWithALocalOneFollowingIt() async throws {
        let sandbox = try GitSandbox()
        let (repository, remote) = try await pushed(sandbox)
        let other = try await sandbox.clone(of: remote)
        try await other.createBranch("lid")
        try sandbox.write("lid\n", to: "lid.scad", in: other.root)
        try await other.commit("Lid")
        try await other.push()
        try await repository.fetch()
        let branch = try #require(
            try await repository.snapshot().remoteBranches.first { $0.name == "remote/lid" }
        )
        try await repository.switchBranch(branch)
        let snapshot = try await repository.snapshot()
        #expect(snapshot.branch == "lid")
        #expect(snapshot.upstream == "remote/lid")
    }

    // MARK: Logins

    /// Enough of a server to see what git offers it: asks for a login, then refuses.
    private final class Log: Sendable {
        let values = Mutex<[String]>([])
    }

    private final class LoginServer: Sendable {
        private let listener: NWListener
        private let seen = Log()

        var logins: [String] { seen.values.withLock { $0 } }
        var url: String { "http://127.0.0.1:\(listener.port?.rawValue ?? 0)/part.git" }

        init() async throws {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            listener = try NWListener(using: parameters)
            let queue = DispatchQueue(label: "login-server")
            let seen = seen
            listener.newConnectionHandler = { connection in
                connection.start(queue: queue)
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, _ in
                    let request = String(decoding: data ?? Data(), as: UTF8.self)
                    let login = request.components(separatedBy: "\r\n")
                        .first { $0.lowercased().hasPrefix("authorization: basic ") }
                        .flatMap { Data(base64Encoded: String($0.dropFirst(21))) }
                    if let login {
                        seen.values.withLock { $0.append(String(decoding: login, as: UTF8.self)) }
                    }
                    let status =
                        login == nil
                        ? "401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"git\"" : "403 Forbidden"
                    let reply = "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                    connection.send(
                        content: Data(reply.utf8),
                        completion: .contentProcessed { _ in connection.cancel() }
                    )
                }
            }
            await withCheckedContinuation { continuation in
                listener.stateUpdateHandler = { [listener] state in
                    if case .ready = state {
                        listener.stateUpdateHandler = nil
                        continuation.resume()
                    }
                }
                listener.start(queue: queue)
            }
        }

        deinit { listener.cancel() }
    }

    @Test(arguments: GitSandbox.Git.allCases)
    func asksForALoginWhenTheServerWantsOne(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        let repository = try await sandbox.committed()
        let server = try await LoginServer()
        try await repository.addRemote(url: server.url)
        let expected = GitFailure.needsCredential(server: try #require(GitSettings.server(of: server.url)))
        await #expect(throws: expected) { try await repository.fetch() }
        await #expect(throws: expected) { try await repository.push() }
        #expect(server.logins.isEmpty)
    }

    /// The saved token reaches its own server, with awkward characters intact.
    @Test(arguments: GitSandbox.Git.allCases)
    func offersTheSavedTokenToItsServer(git: GitSandbox.Git) async throws {
        let sandbox = try GitSandbox(git)
        let repository = try await sandbox.committed()
        let server = try await LoginServer()
        try await repository.addRemote(url: server.url)
        let token = #"p$a(s)s'w"o`rd;&|%s\n"#
        sandbox.settings.set(
            .init(username: "me", token: token),
            for: try #require(GitSettings.server(of: server.url))
        )
        await #expect(throws: GitFailure.self) { try await repository.fetch() }
        #expect(server.logins.first == "me:\(token)")
    }

    @Test func keepsATokenFromOtherServers() async throws {
        let sandbox = try GitSandbox()
        let repository = try await sandbox.committed()
        let server = try await LoginServer()
        try await repository.addRemote(url: server.url)
        sandbox.settings.set(.init(username: "me", token: "secret"), for: "https://github.com")
        await #expect(throws: GitFailure.self) { try await repository.fetch() }
        #expect(server.logins.isEmpty)
    }
}
