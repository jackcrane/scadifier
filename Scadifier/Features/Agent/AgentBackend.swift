import Foundation

/// What a run needs from the server. The real one is `ServerBackend`.
protocol AgentBackend {
    /// Makes the server aware of the thread and claims it. Returns the run's id.
    func start(_ thread: inout LocalThread, model: String) async throws -> String
    func push(_ thread: inout LocalThread, runID: String) async throws
    func turn(
        _ body: JSONValue,
        threadID: String,
        runID: String,
        traceparent: String,
        retrying: @escaping @Sendable (Int) async -> Void,
        update: @escaping @Sendable (StreamAccumulator) async -> Void
    ) async throws -> StreamAccumulator
    func heartbeat(_ runID: String) async
    func end(_ runID: String, outcome: String, pendingToolUseID: String?, stats: JSONValue) async
    /// Spans that have ended, for the server to pass on.
    func export(_ spans: JSONValue) async
}

struct ServerBackend: AgentBackend {
    let client: AgentClient
    let sync: ThreadSync

    func start(_ thread: inout LocalThread, model: String) async throws -> String {
        // The thread has to exist before a run can claim it.
        try await sync.create(&thread)
        let answer = try await client.json(
            "POST",
            "threads/\(thread.summary.id)/runs",
            body: [
                "device_id": .string(AgentDevice.id), "device_name": .string(AgentDevice.name),
                "model": .string(model), "thinking_level": .string(thread.summary.thinkingLevel),
            ]
        )
        guard let id = answer["run_id"]?.stringValue else {
            throw AgentClient.Failure.server(status: 200, message: "No run was started.")
        }
        return id
    }

    func push(_ thread: inout LocalThread, runID: String) async throws {
        try await sync.push(&thread, runID: runID)
    }

    func turn(
        _ body: JSONValue,
        threadID: String,
        runID: String,
        traceparent: String,
        retrying: @escaping @Sendable (Int) async -> Void,
        update: @escaping @Sendable (StreamAccumulator) async -> Void
    ) async throws -> StreamAccumulator {
        try await client.stream(
            body,
            threadID: threadID,
            runID: runID,
            traceparent: traceparent,
            retrying: retrying,
            update: update
        )
    }

    /// Metadata only, and only if the user shares it. Failing to send does not matter.
    func export(_ spans: JSONValue) async {
        guard UserDefaults.standard.object(forKey: PreferenceKey.agentSharesDiagnostics) as? Bool ?? true
        else { return }
        _ = try? await client.send("POST", "telemetry/otlp/v1/traces", body: spans)
    }

    func heartbeat(_ runID: String) async {
        _ = try? await client.send("POST", "runs/\(runID)/heartbeat", body: [:])
    }

    func end(_ runID: String, outcome: String, pendingToolUseID: String?, stats: JSONValue) async {
        var body: [String: JSONValue] = ["outcome": .string(outcome), "stats": stats]
        body["pending_tool_use_id"] = pendingToolUseID.map(JSONValue.string)
        _ = try? await client.send("POST", "runs/\(runID)/end", body: .object(body))
    }
}

/// A made-up identity for this install, not tied to the hardware.
enum AgentDevice {
    static var id: String {
        if let stored = UserDefaults.standard.string(forKey: PreferenceKey.agentDeviceID) { return stored }
        let new = UUID().uuidString.lowercased()
        UserDefaults.standard.set(new, forKey: PreferenceKey.agentDeviceID)
        return new
    }

    static var name: String { Host.current().localizedName ?? "Mac" }
}
