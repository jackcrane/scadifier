import Foundation

/// The tokens kept between launches.
struct AccountCredentials: Codable, Equatable {
    /// The server's session token: long-lived, and revoked by logging out.
    var refreshToken: String
    /// A short-lived JWT for calling the API.
    var accessToken: String

    /// Whether the access token has expired, or will before the app next looks.
    func accessTokenNeedsRefresh(now: Date = .now) -> Bool {
        guard let expiry = Self.expiry(of: accessToken) else { return true }
        return expiry.timeIntervalSince(now) < 6 * 60
    }

    /// The `exp` claim of a JWT, read without verifying it: that is the server's job.
    static func expiry(of jwt: String) -> Date? {
        claims(of: jwt)?.exp.map { Date(timeIntervalSince1970: $0) }
    }

    /// The `sub` claim: who the token names.
    static func subject(of jwt: String) -> String? {
        claims(of: jwt)?.sub
    }

    private struct Claims: Decodable {
        var exp: TimeInterval?
        var sub: String?
    }

    private static func claims(of jwt: String) -> Claims? {
        let parts = jwt.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var payload = parts[1]
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload) else { return nil }
        return try? JSONDecoder().decode(Claims.self, from: data)
    }
}
