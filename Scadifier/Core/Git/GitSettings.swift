import Foundation

/// Who commits are made by, and the logins for remotes.
///
/// Logins are kept in the app's preferences, as the account's tokens are: see
/// `CredentialStore` for why not the Keychain.
nonisolated struct GitSettings: Sendable {
    struct Identity: Sendable, Equatable {
        var name: String
        var email: String
    }

    struct Credential: Codable, Sendable, Equatable {
        var username: String
        var token: String
    }

    // Safe to use from any thread, though not marked so.
    nonisolated(unsafe) var defaults: UserDefaults = .standard

    var identity: Identity? {
        get {
            let name = defaults.string(forKey: PreferenceKey.gitName) ?? ""
            let email = defaults.string(forKey: PreferenceKey.gitEmail) ?? ""
            return name.isEmpty || email.isEmpty ? nil : Identity(name: name, email: email)
        }
        nonmutating set {
            defaults.set(newValue?.name, forKey: PreferenceKey.gitName)
            defaults.set(newValue?.email, forKey: PreferenceKey.gitEmail)
        }
    }

    /// By server, as `https://github.com`.
    private(set) var credentials: [String: Credential] {
        get {
            defaults.data(forKey: PreferenceKey.gitCredentials)
                .flatMap { try? JSONDecoder().decode([String: Credential].self, from: $0) } ?? [:]
        }
        nonmutating set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: PreferenceKey.gitCredentials)
        }
    }

    var servers: [String] { credentials.keys.sorted() }

    func credential(for server: String) -> Credential? { credentials[server] }

    func set(_ credential: Credential?, for server: String) {
        var all = credentials
        all[server] = credential
        credentials = all
    }

    /// The server a login for `url` is kept under; `nil` if it takes none.
    static func server(of url: String) -> String? {
        guard let parts = URLComponents(string: url), let scheme = parts.scheme?.lowercased(),
            ["https", "http"].contains(scheme), let host = parts.host, !host.isEmpty
        else { return nil }
        return "\(scheme)://\(host.lowercased())" + (parts.port.map { ":\($0)" } ?? "")
    }
}
