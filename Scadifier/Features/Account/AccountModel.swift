import Foundation
import Observation

/// Whether someone is logged in, and who.
@Observable
final class AccountModel {
    /// One for the whole app, so the login is kept up while Settings is closed.
    static let shared = AccountModel()

    private static let refreshInterval = Duration.seconds(5 * 60)

    private(set) var profile: AccountProfile?
    private(set) var isLoggedIn: Bool
    private(set) var isBusy = false
    /// What last went wrong, in words.
    private(set) var failure: String?

    @ObservationIgnored private let client: AccountClient?
    @ObservationIgnored private let store: (any CredentialStoring)?
    @ObservationIgnored private var credentials: AccountCredentials?

    convenience init(server: URL? = AccountPage.url) {
        self.init(
            client: server.map { AccountClient(server: $0) },
            store: server.map { CredentialStore(server: $0) }
        )
    }

    init(client: AccountClient?, store: (any CredentialStoring)?) {
        self.client = client
        self.store = store
        credentials = store?.load()
        isLoggedIn = credentials != nil
    }

    /// Renews the login now and then for as long as the app runs, which also pushes back
    /// the day the refresh token expires.
    func keepFresh() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: Self.refreshInterval)
        }
    }

    /// Takes the session the login page produced.
    func logIn(refreshToken: String) async {
        guard let client, let store else { return }
        isBusy = true
        failure = nil
        defer { isBusy = false }
        do {
            let accessToken = try await client.accessToken(refreshToken: refreshToken)
            let new = AccountCredentials(refreshToken: refreshToken, accessToken: accessToken)
            try store.save(new)
            credentials = new
            isLoggedIn = true
        } catch {
            failure = error.localizedDescription
            return
        }
        await refresh()
    }

    /// Checks the session is still good, and renews the access token if it is due.
    func refresh() async {
        guard let client, let store, var current = credentials else { return }
        failure = nil
        do {
            let profile = try await client.profile(refreshToken: current.refreshToken)
            if current.accessTokenNeedsRefresh() {
                current.accessToken = try await client.accessToken(refreshToken: current.refreshToken)
            }
            // A logout or another login may have happened meanwhile.
            guard credentials?.refreshToken == current.refreshToken else { return }
            try store.save(current)
            credentials = current
            self.profile = profile
        } catch AccountClient.Failure.sessionEnded {
            guard credentials?.refreshToken == current.refreshToken else { return }
            forget()
            failure = AccountClient.Failure.sessionEnded.localizedDescription
        } catch {
            failure = error.localizedDescription
        }
    }

    /// Who the access token names.
    var userID: String? {
        credentials.flatMap { AccountCredentials.subject(of: $0.accessToken) }
    }

    /// A token for calling the API, renewed if it is due or if `forceRefresh`.
    func accessToken(forceRefresh: Bool) async -> String? {
        guard let client, let store, var current = credentials else { return nil }
        guard forceRefresh || current.accessTokenNeedsRefresh() else { return current.accessToken }
        do {
            current.accessToken = try await client.accessToken(refreshToken: current.refreshToken)
        } catch AccountClient.Failure.sessionEnded {
            guard credentials?.refreshToken == current.refreshToken else { return nil }
            forget()
            failure = AccountClient.Failure.sessionEnded.localizedDescription
            return nil
        } catch {
            return credentials?.accessToken
        }
        guard credentials?.refreshToken == current.refreshToken else { return nil }
        try? store.save(current)
        credentials = current
        return current.accessToken
    }

    /// What a web view needs to show a page as the logged in user.
    func webCookies() async throws -> [HTTPCookie] {
        guard let client, let refreshToken = credentials?.refreshToken else {
            throw AccountClient.Failure.sessionEnded
        }
        return try await client.webCookies(refreshToken: refreshToken)
    }

    func logOut() async {
        guard let client, let refreshToken = credentials?.refreshToken else { return }
        isBusy = true
        failure = nil
        defer { isBusy = false }
        // Forget the tokens even if the server can't be told.
        forget()
        do {
            try await client.logOut(refreshToken: refreshToken)
        } catch {
            failure = String(
                localized: "Logged out on this Mac, but the server couldn't be told to end the session."
            )
        }
    }

    private func forget() {
        store?.delete()
        credentials = nil
        profile = nil
        isLoggedIn = false
    }
}
