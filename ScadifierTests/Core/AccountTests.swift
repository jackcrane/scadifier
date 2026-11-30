import Foundation
import Testing

@testable import Scadifier

@Suite(.quick(.seconds(5)))
struct TokenExpiryTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func credentials(expiringIn seconds: TimeInterval) -> AccountCredentials {
        AccountCredentials(refreshToken: "refresh", accessToken: jwt(expiring: now + seconds))
    }

    @Test func readsTheExpiryClaim() {
        #expect(AccountCredentials.expiry(of: jwt(expiring: now)) == now)
    }

    @Test(arguments: ["", "a", "ab", "abc", "??>>"])
    func readsURLSafeBase64OfAnyLength(_ padding: String) {
        let token = jwt(expiring: now, claims: "\"x\":\"\(padding)\",")
        #expect(AccountCredentials.expiry(of: token) == now)
    }

    @Test(arguments: ["", "not-a-token", "a.b", "a.!!!.c", "a.e30.c"])
    func hasNoExpiryForAMalformedToken(_ token: String) {
        #expect(AccountCredentials.expiry(of: token) == nil)
        let credentials = AccountCredentials(refreshToken: "refresh", accessToken: token)
        #expect(credentials.accessTokenNeedsRefresh(now: now))
    }

    @Test(arguments: [-60.0, 0, 60, 359])
    func isRenewedWhenExpiredOrAboutTo(_ seconds: TimeInterval) {
        #expect(credentials(expiringIn: seconds).accessTokenNeedsRefresh(now: now))
    }

    @Test(arguments: [360.0, 900])
    func isKeptWhileItOutlastsTheNextCheck(_ seconds: TimeInterval) {
        #expect(!credentials(expiringIn: seconds).accessTokenNeedsRefresh(now: now))
    }
}

@Suite(.quick(.seconds(5)))
struct AccountClientTests {
    private let server = StubServer()

    @Test func decodesTheProfile() throws {
        let profile = try #require(try AccountProfile.decode(Data(profileJSON.utf8)))
        #expect(profile.user.email == "person@example.com")
        #expect(abs(profile.user.createdAt.timeIntervalSince1970 - 1_795_983_330.123) < 0.01)
    }

    @Test func decodesAnEndedSessionAsNothing() throws {
        #expect(try AccountProfile.decode(Data("null".utf8)) == nil)
    }

    @Test func authorizesWithTheRefreshToken() async throws {
        server.reply("token", .init(body: #"{"token":"access"}"#))
        #expect(try await server.client.accessToken(refreshToken: "refresh") == "access")

        let request = try #require(server.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer refresh")
        #expect(request.value(forHTTPHeaderField: "Origin") == server.url.absoluteString)
    }

    @Test func logsOutWithAPost() async throws {
        server.reply("sign-out", .init())
        try await server.client.logOut(refreshToken: "refresh")

        let request = try #require(server.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer refresh")
    }

    @Test func reportsARejectedTokenAsAnEndedSession() async {
        server.reply("token", .init(status: 401))
        await #expect {
            try await server.client.accessToken(refreshToken: "refresh")
        } throws: { error in
            if case AccountClient.Failure.sessionEnded = error { true } else { false }
        }
    }

    @Test func reportsOtherStatusesAsServerErrors() async {
        server.reply("token", .init(status: 500))
        await #expect {
            try await server.client.accessToken(refreshToken: "refresh")
        } throws: { error in
            if case AccountClient.Failure.server(status: 500) = error { true } else { false }
        }
    }

    @Test func tradesTheSessionForAWebViewsCookie() async throws {
        server.reply("one-time-token/generate", .init(body: #"{"token":"once"}"#))
        server.reply(
            "one-time-token/verify",
            .init(headers: ["Set-Cookie": "better-auth.session_token=signed; Path=/; HttpOnly"])
        )
        let cookies = try await server.client.webCookies(refreshToken: "refresh")

        #expect(cookies.map(\.name) == ["better-auth.session_token"])
        #expect(cookies.first?.value == "signed")
        #expect(cookies.first?.domain == server.url.host())
        // The one-time token is what is traded: the refresh token is never in a body.
        #expect(server.requests.map(\.httpMethod) == ["GET", "POST"])
        #expect(server.requests.last?.url?.path() == "/api/auth/one-time-token/verify")
    }

    @Test func reportsAnEndedSessionWhenAPageCannotBeLoggedIn() async {
        server.reply("one-time-token/generate", .init(status: 401))
        await #expect {
            try await server.client.webCookies(refreshToken: "refresh")
        } throws: { error in
            if case AccountClient.Failure.sessionEnded = error { true } else { false }
        }
        #expect(server.requests.count == 1)
    }

    @Test func sendsNoCookies() {
        let configuration = AccountClient.cookieless.configuration
        #expect(!configuration.httpShouldSetCookies)
        #expect(configuration.httpCookieStorage == nil)
    }
}

@Suite(.quick(.seconds(5)))
struct AccountPageTests {
    private let local = URL(string: "http://localhost:3000")!
    private let hosted = URL(string: "https://example.com")!

    @Test func acceptsItsOwnOrigin() {
        #expect(AccountPage.hasOrigin(scheme: "http", host: "localhost", port: 3000, of: local))
        #expect(AccountPage.hasOrigin(scheme: "https", host: "example.com", port: 0, of: hosted))
    }

    @Test(arguments: [
        ("http", "example.com", 0), ("https", "evil.example.com", 0), ("https", "example.com", 8443),
    ])
    func refusesAnyOtherOrigin(scheme: String, host: String, port: Int) {
        #expect(!AccountPage.hasOrigin(scheme: scheme, host: host, port: port, of: hosted))
    }
}

/// Uses the real preferences, under a server name no real login has.
@Suite(.quick(.seconds(5)))
struct CredentialStoreTests {
    private static func store() -> CredentialStore {
        CredentialStore(server: URL(string: "http://\(UUID().uuidString).test")!)
    }

    @Test func savesReplacesAndDeletes() throws {
        let store = Self.store()
        defer { store.delete() }
        #expect(store.load() == nil)

        let first = AccountCredentials(refreshToken: "one", accessToken: "a")
        try store.save(first)
        #expect(store.load() == first)

        let second = AccountCredentials(refreshToken: "two", accessToken: "b")
        try store.save(second)
        #expect(store.load() == second)

        store.delete()
        #expect(store.load() == nil)
    }

    @Test func keepsServersApart() throws {
        let first = Self.store()
        let second = Self.store()
        defer { first.delete() }
        try first.save(AccountCredentials(refreshToken: "one", accessToken: "a"))
        #expect(second.load() == nil)
    }
}
