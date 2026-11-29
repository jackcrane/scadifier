import Foundation

/// Who is logged in, as the server's `get-session` describes it.
struct AccountProfile: Decodable, Equatable {
    struct User: Decodable, Equatable {
        let name: String
        let email: String
        let createdAt: Date
    }

    struct Session: Decodable, Equatable {
        /// When the refresh token stops working unless it is used again.
        let expiresAt: Date
    }

    let user: User
    let session: Session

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
