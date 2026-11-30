import Foundation
import Synchronization

@testable import Scadifier

/// A stand-in for `api/` that answers inside the process. Each one has its own
/// host name, so tests don't see each other's requests.
nonisolated final class StubServer: Sendable {
    struct Reply: Sendable {
        var status = 200
        var body = "{}"
        var delay: TimeInterval = 0
        var isOffline = false
        var headers: [String: String] = [:]

        static let offline = Reply(isOffline: true)
    }

    let url: URL
    private let replies = Mutex<[String: Reply]>([:])
    private let received = Mutex<[URLRequest]>([])

    private static let servers = Mutex<[String: StubServer]>([:])

    init() {
        url = URL(string: "http://\(UUID().uuidString.lowercased()).test:3000")!
        Self.servers.withLock { $0[url.host()!] = self }
    }

    /// Answers `/api/auth/<path>`. Anything else gets a 404.
    func reply(_ path: String, _ reply: Reply) {
        replies.withLock { $0["/api/auth/\(path)"] = reply }
    }

    var requests: [URLRequest] { received.withLock { $0 } }

    @MainActor var client: AccountClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Transport.self]
        return AccountClient(server: url, session: URLSession(configuration: configuration))
    }

    private func answer(_ request: URLRequest) -> Reply {
        received.withLock { $0.append(request) }
        return replies.withLock { $0[request.url!.path()] } ?? Reply(status: 404)
    }

    private final class Transport: URLProtocol, @unchecked Sendable {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}

        override func startLoading() {
            let host = request.url!.host()!
            guard let server = StubServer.servers.withLock({ $0[host] }) else { return }
            let reply = server.answer(request)
            DispatchQueue.global().asyncAfter(deadline: .now() + reply.delay) { [self] in
                if reply.isOffline {
                    client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
                    return
                }
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: reply.status,
                    httpVersion: nil,
                    headerFields: reply.headers
                )!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
        }
    }
}

/// A JWT that expires at `expiry`. Its signature is not real: the app never checks it.
nonisolated func jwt(expiring expiry: Date, claims: String = "") -> String {
    let payload = Data("{\(claims)\"exp\":\(Int(expiry.timeIntervalSince1970))}".utf8)
        .base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
    return "header.\(payload).signature"
}

nonisolated let profileJSON = """
    {"user":{"email":"person@example.com","createdAt":"2026-11-29T20:15:30.123Z"},"session":{}}
    """
