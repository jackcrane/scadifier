import Foundation

/// Who is logged in, as the server's `get-session` describes it.
struct AccountProfile: Decodable, Equatable {
    struct User: Decodable, Equatable {
        let email: String
        let createdAt: Date
    }

    let user: User

    static func decode(_ data: Data) throws -> AccountProfile? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        }
        // The server answers `null` for a session that has ended.
        return try decoder.decode(AccountProfile?.self, from: data)
    }
}
