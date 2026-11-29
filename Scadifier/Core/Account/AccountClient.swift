import Foundation

/// Talks to the account endpoints of `api/`, authorized by the refresh token.
struct AccountClient {
    enum Failure: LocalizedError {
        case sessionEnded
        case server(status: Int)

        var errorDescription: String? {
            switch self {
            case .sessionEnded: String(localized: "Your session has ended. Log in again.")
            case .server(let status): String(localized: "The server answered with error \(status).")
            }
        }
    }

    let server: URL
    private let session: URLSession

    init(server: URL, session: URLSession = Self.cookieless) {
        self.server = server
        self.session = session
    }

    /// No cookies: the token alone says who is asking.
    static let cookieless: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    func accessToken(refreshToken: String) async throws -> String {
        struct Response: Decodable { let token: String }
        let data = try await send("token", refreshToken: refreshToken)
        return try JSONDecoder().decode(Response.self, from: data).token
    }

    /// Also extends the session, when it is due.
    func profile(refreshToken: String) async throws -> AccountProfile {
        let data = try await send("get-session", refreshToken: refreshToken)
        guard let profile = try AccountProfile.decode(data) else { throw Failure.sessionEnded }
        return profile
    }

    func logOut(refreshToken: String) async throws {
        _ = try await send("sign-out", method: "POST", refreshToken: refreshToken)
    }

    private func send(_ path: String, method: String = "GET", refreshToken: String) async throws -> Data {
        var request = URLRequest(url: server.appending(path: "api/auth/\(path)"))
        request.httpMethod = method
        request.setValue("Bearer \(refreshToken)", forHTTPHeaderField: "Authorization")
        // The server rejects some requests from an unknown origin.
        var origin = URLComponents()
        origin.scheme = server.scheme
        origin.host = server.host()
        origin.port = server.port
        request.setValue(origin.string, forHTTPHeaderField: "Origin")
        if method == "POST" {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data("{}".utf8)
        }

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw Failure.sessionEnded }
        guard (200..<300).contains(status) else { throw Failure.server(status: status) }
        return data
    }
}
