import Foundation

/// Where the tokens are kept between launches.
protocol CredentialStoring {
    func load() -> AccountCredentials?
    func save(_ credentials: AccountCredentials) throws
    func delete()
}

/// Keeps the tokens in the app's preferences, separately for each server.
///
/// Not the Keychain: it asks for the login password when a differently signed
/// build reads an item, which every ad-hoc signed rebuild is.
struct CredentialStore: CredentialStoring {
    let server: URL

    private var key: String { "account.credentials.\(server.absoluteString)" }

    func load() -> AccountCredentials? {
        UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(AccountCredentials.self, from: $0) }
    }

    func save(_ credentials: AccountCredentials) throws {
        UserDefaults.standard.set(try JSONEncoder().encode(credentials), forKey: key)
    }

    func delete() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}
