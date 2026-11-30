import Foundation

/// One message of a thread, as stored. `seq` is `nil` until the server has it.
nonisolated struct AgentMessage: Sendable, Equatable, Identifiable, Codable {
    enum Role: String, Sendable, Codable {
        case user, assistant
    }

    enum Kind: String, Sendable, Codable {
        case message, summary
        case systemNote = "system_note"
    }

    var id = UUID().uuidString.lowercased()
    var seq: Int?
    var role: Role
    var kind = Kind.message
    var content: [JSONValue]
    /// Cut off partway. Shown, but never sent to the model.
    var incomplete = false
    var model: String?
    var usage: JSONValue?
    var runID: String?
    var createdAt = Date.now

    var toolUses: [ToolUse] { role == .assistant ? content.compactMap(ToolUse.init) : [] }

    var answeredToolIDs: [String] {
        content.compactMap { block in
            block["type"]?.stringValue == "tool_result" ? block["tool_use_id"]?.stringValue : nil
        }
    }

    /// The form the thread store takes.
    var wire: JSONValue {
        var value: [String: JSONValue] = [
            "client_msg_id": .string(id), "role": .string(role.rawValue), "kind": .string(kind.rawValue),
            "content": .array(content), "incomplete": .bool(incomplete),
        ]
        value["model"] = model.map(JSONValue.string)
        value["usage"] = usage
        value["run_id"] = runID.map(JSONValue.string)
        return .object(value)
    }

    init(role: Role, content: [JSONValue], kind: Kind = .message) {
        self.role = role
        self.content = content
        self.kind = kind
    }

    init?(wire: JSONValue) {
        guard let id = wire["client_msg_id"]?.stringValue,
            let role = wire["role"]?.stringValue.flatMap(Role.init),
            let content = wire["content"]?.arrayValue
        else { return nil }
        self.id = id
        self.role = role
        self.content = content
        seq = wire["seq"]?.intValue
        kind = wire["kind"]?.stringValue.flatMap(Kind.init) ?? .message
        incomplete = wire["incomplete"]?.boolValue ?? false
        model = wire["model"]?.stringValue
        usage = wire["usage"].flatMap { $0 == .null ? nil : $0 }
        runID = wire["run_id"]?.stringValue
        createdAt = wire["created_at"]?.stringValue.flatMap(AgentDate.parse) ?? .now
    }
}

nonisolated enum AgentDate {
    static func parse(_ text: String) -> Date? {
        try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
}

/// What the list of conversations shows.
nonisolated struct ThreadSummary: Sendable, Equatable, Identifiable, Codable {
    var id: String
    var title: String?
    var model: String
    var thinkingLevel = "standard"
    var updatedAt = Date.now
    var isArchived = false
    var isPinned = false
    var version = 1
    var runState = "idle"
    var runDeviceID: String?
    var runDeviceName: String?
    var lastOutcome: String?
    var messageCount = 0
    var snippet: String?
    var costMicroUSD = 0
    /// Every token of the conversation, cached or not. Optional, as conversations
    /// saved before it was counted have none.
    var tokens: Int?
    /// The file the conversation is about (see `FileIdentity`); the server calls
    /// it `project_ref`. `nil` for conversations begun before files existed.
    var fileID: String?

    var displayTitle: String { title ?? String(localized: "New conversation") }

    init(id: String, model: String, thinkingLevel: String) {
        self.id = id
        self.model = model
        self.thinkingLevel = thinkingLevel
    }

    init?(wire: JSONValue) {
        guard let id = wire["id"]?.stringValue, let model = wire["model"]?.stringValue else { return nil }
        self.id = id
        self.model = model
        title = wire["title"]?.stringValue
        thinkingLevel = wire["thinking_level"]?.stringValue ?? "standard"
        updatedAt = wire["updated_at"]?.stringValue.flatMap(AgentDate.parse) ?? .now
        isArchived = wire["archived"]?.boolValue ?? false
        isPinned = wire["pinned"]?.boolValue ?? false
        version = wire["version"]?.intValue ?? 1
        runState = wire["run_state"]?.stringValue ?? "idle"
        runDeviceID = wire["run_device_id"]?.stringValue
        runDeviceName = wire["run_device_name"]?.stringValue
        lastOutcome = wire["last_outcome"]?.stringValue
        messageCount = wire["message_count"]?.intValue ?? 0
        snippet = wire["snippet"]?.stringValue
        fileID = wire["project_ref"]?["file_id"]?.stringValue
        let totals = wire["usage_totals"]
        costMicroUSD = totals?["cost_micro_usd"]?.intValue ?? 0
        tokens = ["input", "output", "cache_read", "cache_write"].reduce(0) {
            $0 + (totals?[$1]?.intValue ?? 0)
        }
    }
}

/// The project as it was before a change, to go back to. Kept on this Mac only.
nonisolated struct Checkpoint: Sendable, Equatable, Codable, Identifiable {
    var id: String
    var text: String
    /// How many changes to a project's files had been made; `nil` for a checkpoint
    /// of a file on its own.
    var changes: Int?
}

/// One file of a project as the assistant found it and as it left it. `nil` where
/// there was no file. Paths are from the project folder.
nonisolated struct FileChange: Sendable, Equatable, Codable {
    var path: String
    var before: String?
    var after: String?

    /// Each file's changes taken together, leaving out what ended as it began.
    static func net(_ changes: some Sequence<FileChange>) -> [FileChange] {
        var order: [String] = []
        var found: [String: FileChange] = [:]
        for change in changes {
            if found[change.path] == nil {
                order.append(change.path)
                found[change.path] = change
            } else {
                found[change.path]?.after = change.after
            }
        }
        return order.compactMap { found[$0] }.filter { $0.before != $0.after }
    }
}

/// Everything the app keeps about one conversation.
nonisolated struct LocalThread: Sendable, Equatable, Codable {
    var summary: ThreadSummary
    var messages: [AgentMessage] = []
    var isOnServer = false
    var uploadedImages: Set<String> = []
    var checkpoints: [Checkpoint] = []
    /// The checkpoint taken as the last run began, for "Undo run".
    var runStartCheckpoint: String?
    /// What the assistant has done to a project's files, in order. Like the
    /// checkpoints, kept on this Mac only.
    var fileChanges: [FileChange]?
    /// The project's text as the last run left it.
    var lastText: String?
    /// The trace of the run that stopped to ask something, for the next to link to.
    var waitingTrace: String?

    var lastSeq: Int { messages.compactMap(\.seq).max() ?? 0 }
}

/// A model the server offers.
nonisolated struct AgentModelInfo: Sendable, Equatable, Identifiable {
    var id: String
    var name: String
    var contextWindow: Int
    /// Request fields for each thinking setting the model allows.
    var thinkingLevels: [String: JSONValue]

    init?(wire: JSONValue) {
        guard let id = wire["id"]?.stringValue, let name = wire["display_name"]?.stringValue else {
            return nil
        }
        self.id = id
        self.name = name
        contextWindow = wire["context_window"]?.intValue ?? 200_000
        thinkingLevels = wire["thinking_levels"]?.objectValue ?? [:]
    }

    /// The request fields for a setting, or the nearest one this model has.
    func fields(forThinking level: String) -> [String: JSONValue] {
        (thinkingLevels[level] ?? thinkingLevels["standard"])?.objectValue ?? [:]
    }
}
