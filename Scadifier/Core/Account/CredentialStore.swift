import Foundation
import Security

/// Where the tokens are kept between launches.
protocol CredentialStoring {
    func load() -> AccountCredentials?
    func save(_ credentials: AccountCredentials) throws
    func delete()
}

/// Keeps the tokens in the Keychain, separately for each server.
struct CredentialStore: CredentialStoring {
    let server: URL

    private var query: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "com.jackcrane.Scadifier.account",
            kSecAttrAccount: server.absoluteString,
        ]
    }

    func load() -> AccountCredentials? {
        var query = query
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data
        else { return nil }
        return try? JSONDecoder().decode(AccountCredentials.self, from: data)
    }

    func save(_ credentials: AccountCredentials) throws {
        let value = [kSecValueData: try JSONEncoder().encode(credentials)]
        var status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(value) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    func delete() {
        SecItemDelete(query as CFDictionary)
    }
}
