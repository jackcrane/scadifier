import Foundation
import Testing

@testable import Scadifier

private final class MemoryStore: CredentialStoring {
    var saved: AccountCredentials?

    init(_ saved: AccountCredentials? = nil) {
        self.saved = saved
    }

    func load() -> AccountCredentials? { saved }
    func save(_ credentials: AccountCredentials) throws { saved = credentials }
    func delete() { saved = nil }
}

@Suite(.quick(.seconds(5)))
struct AccountModelTests {
    private let server = StubServer()
    private let fresh = jwt(expiring: .now + 900)
    private let stale = jwt(expiring: .now - 1)

    init() {
        server.reply("token", .init(body: "{\"token\":\"\(fresh)\"}"))
        server.reply("get-session", .init(body: profileJSON))
        server.reply("sign-out", .init())
    }

    private func loggedIn(accessToken: String) -> (AccountModel, MemoryStore) {
        let store = MemoryStore(AccountCredentials(refreshToken: "refresh", accessToken: accessToken))
        return (AccountModel(client: server.client, store: store), store)
    }

    private var paths: [String] { server.requests.map { $0.url!.lastPathComponent } }

    @Test func startsLoggedOutWithNothingStored() async {
        let account = AccountModel(client: server.client, store: MemoryStore())
        await account.refresh()
        #expect(!account.isLoggedIn)
        #expect(server.requests.isEmpty)
    }

    @Test func loggingInStoresBothTokens() async {
        let store = MemoryStore()
        let account = AccountModel(client: server.client, store: store)
        await account.logIn(refreshToken: "refresh")

        #expect(account.isLoggedIn)
        #expect(account.profile?.user.email == "person@example.com")
        #expect(store.saved == AccountCredentials(refreshToken: "refresh", accessToken: fresh))
        #expect(account.failure == nil)
    }

    @Test func aRejectedLoginStoresNothing() async {
        server.reply("token", .init(status: 401))
        let store = MemoryStore()
        let account = AccountModel(client: server.client, store: store)
        await account.logIn(refreshToken: "refresh")

        #expect(!account.isLoggedIn)
        #expect(store.saved == nil)
        #expect(account.failure != nil)
    }

    @Test func restoresAStoredLogin() {
        let (account, _) = loggedIn(accessToken: fresh)
        #expect(account.isLoggedIn)
    }

    @Test func renewsAnExpiredAccessTokenWithoutLoggingIn() async {
        let (account, store) = loggedIn(accessToken: stale)
        await account.refresh()

        #expect(account.isLoggedIn)
        #expect(store.saved?.accessToken == fresh)
        #expect(store.saved?.refreshToken == "refresh")
        #expect(paths == ["get-session", "token"])
    }

    @Test func keepsAnAccessTokenThatIsStillGood() async {
        let (account, store) = loggedIn(accessToken: fresh)
        await account.refresh()
        #expect(store.saved?.accessToken == fresh)
        #expect(paths == ["get-session"])
    }

    @Test(arguments: ["null", ""])
    func logsOutWhenTheSessionHasEnded(_ body: String) async {
        // The server says so with `null`, or by refusing the token.
        server.reply("get-session", body.isEmpty ? .init(status: 401) : .init(body: body))
        let (account, store) = loggedIn(accessToken: fresh)
        await account.refresh()

        #expect(!account.isLoggedIn)
        #expect(store.saved == nil)
        #expect(account.failure != nil)
    }

    @Test(arguments: [StubServer.Reply.offline, StubServer.Reply(status: 503)])
    func staysLoggedInWhileTheServerIsUnavailable(_ reply: StubServer.Reply) async {
        server.reply("get-session", reply)
        let (account, store) = loggedIn(accessToken: stale)
        await account.refresh()

        #expect(account.isLoggedIn)
        #expect(store.saved?.refreshToken == "refresh")
        #expect(account.failure != nil)
    }

    @Test func loggingOutEndsTheSessionAndForgetsTheTokens() async {
        let (account, store) = loggedIn(accessToken: fresh)
        await account.logOut()

        #expect(!account.isLoggedIn)
        #expect(store.saved == nil)
        #expect(paths == ["sign-out"])
        #expect(account.failure == nil)
    }

    @Test func loggingOutOfflineStillForgetsTheTokens() async {
        server.reply("sign-out", .offline)
        let (account, store) = loggedIn(accessToken: fresh)
        await account.logOut()

        #expect(!account.isLoggedIn)
        #expect(store.saved == nil)
        #expect(account.failure != nil)
    }

    @Test func aRefreshFinishingAfterLogoutDoesNotLogBackIn() async throws {
        server.reply("get-session", .init(body: profileJSON, delay: 0.3))
        let (account, store) = loggedIn(accessToken: fresh)
        let refresh = Task { await account.refresh() }
        while server.requests.isEmpty { try await Task.sleep(for: .milliseconds(5)) }

        await account.logOut()
        await refresh.value

        #expect(!account.isLoggedIn)
        #expect(account.profile == nil)
        #expect(store.saved == nil)
    }
}
