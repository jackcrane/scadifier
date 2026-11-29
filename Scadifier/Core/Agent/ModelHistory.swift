import Foundation

/// Builds the messages the model is sent from the thread as stored, keeping the
/// conversation well formed.
///
/// What has been sent once is sent the same way ever after. The model's thinking is
/// bound to everything before it, so changing an earlier message, even to drop an
/// old picture, makes the API refuse the request.
nonisolated enum ModelHistory {
    static func messages(from thread: [AgentMessage]) -> [JSONValue] {
        var turns: [(role: AgentMessage.Role, content: [JSONValue])] = []
        for message in thread where !message.incomplete && message.kind != .systemNote {
            // The API refuses empty text.
            let content = message.content.filter {
                $0["type"]?.stringValue != "text" || $0["text"]?.stringValue != ""
            }
            guard !content.isEmpty else { continue }
            if turns.last?.role == message.role {
                turns[turns.count - 1].content += content
            } else {
                turns.append((message.role, content))
            }
        }

        // Every tool call is answered by the next turn, results first and in order.
        var index = 0
        while index < turns.count {
            let calls = turns[index].role == .assistant ? turns[index].content.compactMap(ToolUse.init) : []
            if !calls.isEmpty {
                if index + 1 >= turns.count { turns.append((.user, [])) }
                var rest = turns[index + 1].content
                var results: [JSONValue] = []
                for call in calls {
                    if let found = rest.firstIndex(where: { $0["tool_use_id"]?.stringValue == call.id }) {
                        results.append(rest.remove(at: found))
                    } else {
                        results.append(interrupted(call.id))
                    }
                }
                turns[index + 1].content = results + rest.filter { $0["type"]?.stringValue != "tool_result" }
            }
            index += 1
        }

        return turns.map { ["role": .string($0.role.rawValue), "content": .array($0.content)] }
    }

    static func interrupted(_ id: String) -> JSONValue {
        ContentBlock.toolResult(id, [ContentBlock.text("Cancelled before it finished.")], isError: true)
    }

    /// Marks the end of the history for the prompt cache.
    static func caching(_ messages: [JSONValue]) -> [JSONValue] {
        var messages = messages
        guard var last = messages.last, var content = last["content"]?.arrayValue, !content.isEmpty
        else { return messages }
        content[content.count - 1]["cache_control"] = ["type": "ephemeral"]
        last["content"] = .array(content)
        messages[messages.count - 1] = last
        return messages
    }
}
