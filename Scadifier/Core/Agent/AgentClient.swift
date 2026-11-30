import Foundation

/// Talks to `/v1/agent` of the Scadifier API, the only place the app sends
/// anything for the assistant. The API holds the AI provider's key; the app has none.
nonisolated struct AgentClient: Sendable {
    enum Failure: LocalizedError, Equatable {
        case signInRequired
        case offline
        case quota(String)
        case disabled(String)
        /// Worth trying again after a wait.
        case busy(retryAfter: Double?)
        case conflict(type: String, body: JSONValue)
        case server(status: Int, message: String)
        case interrupted(String)

        var errorDescription: String? {
            switch self {
            case .signInRequired: String(localized: "Log in again to use the assistant.")
            case .offline: String(localized: "The Scadifier server can't be reached.")
            case .quota(let message), .disabled(let message): message
            case .busy: String(localized: "The assistant is busy. Try again in a moment.")
            case .conflict(_, let body):
                body["error"]?["message"]?.stringValue
                    ?? String(localized: "The conversation changed elsewhere.")
            case .server(let status, let message):
                message.isEmpty ? String(localized: "The server answered with error \(status).") : message
            case .interrupted(let message): message
            }
        }
    }

    let server: URL
    /// The access token; `true` asks for a new one.
    let token: @Sendable (Bool) async -> String?
    var session = Self.defaultSession

    static let defaultSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        // A long think sends nothing for a while.
        configuration.timeoutIntervalForRequest = 180
        return URLSession(configuration: configuration)
    }()

    private func request(
        _ method: String,
        _ path: String,
        query: [URLQueryItem],
        body: Data?,
        headers: [String: String],
        token: String
    ) -> URLRequest {
        // Telemetry has an endpoint of its own beside the assistant's.
        var url = server.appending(path: path.hasPrefix("telemetry/") ? "v1/\(path)" : "v1/agent/\(path)")
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        return request
    }

    /// Sends, renewing the token once if the server refuses it.
    private func authorized<T>(
        _ send: (String) async throws -> (T, URLResponse)
    ) async throws -> (T, HTTPURLResponse) {
        for fresh in [false, true] {
            guard let token = await token(fresh) else { throw Failure.signInRequired }
            do {
                let (value, response) = try await send(token)
                guard let http = response as? HTTPURLResponse else { throw Failure.offline }
                if http.statusCode != 401 { return (value, http) }
            } catch let error as URLError {
                if error.code == .cancelled { throw CancellationError() }
                throw Failure.offline
            }
        }
        throw Failure.signInRequired
    }

    private static func failure(_ response: HTTPURLResponse, _ data: Data) -> Failure {
        let body = (try? JSONValue.parse(data)) ?? .null
        let type = body["error"]?["type"]?.stringValue ?? ""
        let message = body["error"]?["message"]?.stringValue ?? ""
        let retryAfter = response.value(forHTTPHeaderField: "retry-after").flatMap(Double.init)
        switch response.statusCode {
        case 429 where type == "quota_exceeded": return .quota(message)
        case 503 where type == "agent_disabled": return .disabled(message)
        case 429, 500, 502, 503, 504, 529: return .busy(retryAfter: retryAfter)
        case 409: return .conflict(type: type, body: body)
        default: return .server(status: response.statusCode, message: message)
        }
    }

    @discardableResult
    func send(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        body: JSONValue? = nil,
        raw: Data? = nil,
        headers: [String: String] = [:]
    ) async throws -> Data {
        let payload = raw ?? body?.data()
        let (data, response) = try await authorized { token in
            try await session.data(
                for: request(method, path, query: query, body: payload, headers: headers, token: token)
            )
        }
        guard (200..<300).contains(response.statusCode) else { throw Self.failure(response, data) }
        return data
    }

    func json(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        body: JSONValue? = nil
    ) async throws -> JSONValue {
        try JSONValue.parse(try await send(method, path, query: query, body: body))
    }

    /// What the logged in user has used of this billing cycle, and has bought on top.
    struct Usage: Equatable {
        var isSubscribed: Bool
        /// Of the subscription's allowance, from 0 to 100.
        var periodPercent: Double
        var topUpBalanceUSD: Double
    }

    func usage() async throws -> Usage {
        let body = try await json("GET", "usage")
        return Usage(
            isSubscribed: body["subscribed"]?.boolValue == true,
            periodPercent: body["period_percent"]?.doubleValue ?? 0,
            topUpBalanceUSD: Double(body["topup_balance_micro_usd"]?.intValue ?? 0) / 1_000_000
        )
    }

    /// One turn of the model. `update` hears the message as it grows. Busy answers
    /// are retried; a stream that breaks is returned as far as it got.
    @concurrent
    func stream(
        _ body: JSONValue,
        threadID: String,
        runID: String?,
        traceparent: String? = nil,
        attempts: Int = 5,
        retrying: @Sendable (Int) async -> Void = { _ in },
        update: @Sendable (StreamAccumulator) async -> Void
    ) async throws -> StreamAccumulator {
        var headers = ["X-Agent-Thread-Id": threadID]
        headers["X-Agent-Run-Id"] = runID
        headers["traceparent"] = traceparent
        let payload = body.data()
        var attempt = 1
        while true {
            do {
                let (bytes, response) = try await authorized { token in
                    try await session.bytes(
                        for: request(
                            "POST",
                            "messages",
                            query: [],
                            body: payload,
                            headers: headers,
                            token: token
                        )
                    )
                }
                guard response.statusCode == 200 else {
                    var data = Data()
                    for try await byte in bytes where data.count < 100_000 { data.append(byte) }
                    throw Self.failure(response, data)
                }
                return try await read(bytes, update: update)
            } catch let error as Failure {
                let delay: Double
                switch error {
                case .busy(let retryAfter): delay = retryAfter ?? 0
                case .offline: delay = 0
                default: throw error
                }
                guard attempt < attempts else { throw error }
                await retrying(attempt)
                let backoff = min(pow(2, Double(attempt - 1)), 20) * Double.random(in: 0.8...1.2)
                try await Task.sleep(for: .seconds(min(max(delay, backoff), 60)))
                attempt += 1
            }
        }
    }

    private func read(
        _ bytes: URLSession.AsyncBytes,
        update: @Sendable (StreamAccumulator) async -> Void
    ) async throws -> StreamAccumulator {
        var parser = SSEParser()
        var message = StreamAccumulator()
        var lastUpdate = ContinuousClock.now
        do {
            for try await byte in bytes {
                guard let event = parser.push(byte) else { continue }
                let blocks = message.content.count
                message.receive(event)
                // Often enough to look live, without redrawing for every few characters.
                if message.content.count != blocks || ContinuousClock.now - lastUpdate > .milliseconds(60) {
                    lastUpdate = .now
                    await update(message)
                }
            }
        } catch {
            try Task.checkCancellation()
        }
        try Task.checkCancellation()
        await update(message)
        return message
    }
}
