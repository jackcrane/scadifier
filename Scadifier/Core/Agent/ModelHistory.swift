import Foundation

/// Builds the messages the model is sent from the thread as stored. The thread keeps
/// everything; this trims old pictures and keeps the conversation well formed.
nonisolated enum ModelHistory {
    /// Renders older than this many are replaced with a note.
    static let rendersKept = 2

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

        trimRenders(&turns)
        return turns.map { ["role": .string($0.role.rawValue), "content": .array($0.content)] }
    }

    static func interrupted(_ id: String) -> JSONValue {
        ContentBlock.toolResult(id, [ContentBlock.text("Cancelled before it finished.")], isError: true)
    }

    private static func trimRenders(_ turns: inout [(role: AgentMessage.Role, content: [JSONValue])]) {
        let renderCalls = Set(
            turns.flatMap { $0.content.compactMap(ToolUse.init) }
                .filter { $0.name == "render_views" }.map(\.id)
        )
        var seen = 0
        for turn in turns.indices.reversed() where turns[turn].role == .user {
            for block in turns[turn].content.indices.reversed() {
                let value = turns[turn].content[block]
                guard let id = value["tool_use_id"]?.stringValue, renderCalls.contains(id),
                    let content = value["content"]?.arrayValue,
                    content.contains(where: { ContentBlock.imageID($0) != nil })
                else { continue }
                seen += 1
                guard seen > rendersKept else { continue }
                turns[turn].content[block]["content"] = .array(
                    content.map {
                        ContentBlock.imageID($0) == nil
                            ? $0 : ContentBlock.text("[render omitted. Re-render if needed]")
                    }
                )
            }
        }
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
