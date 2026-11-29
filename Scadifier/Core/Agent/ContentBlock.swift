import Foundation

/// The content blocks the app makes and looks for.
nonisolated enum ContentBlock {
    static let contextTag = "<scadifier_context>"

    static func text(_ text: String) -> JSONValue {
        ["type": "text", "text": .string(text)]
    }

    /// An image kept by the app and the thread store, not sent inline.
    static func image(_ id: String) -> JSONValue {
        ["type": "image", "source": ["type": "scadifier_image", "image_id": .string(id)]]
    }

    static func toolResult(_ id: String, _ content: [JSONValue], isError: Bool = false) -> JSONValue {
        var block: [String: JSONValue] = [
            "type": "tool_result", "tool_use_id": .string(id), "content": .array(content),
        ]
        if isError { block["is_error"] = true }
        return .object(block)
    }

    static func imageID(_ block: JSONValue) -> String? {
        block["type"]?.stringValue == "image" ? block["source"]?["image_id"]?.stringValue : nil
    }

    /// Every image a message refers to, including those inside tool results.
    static func imageIDs(in content: [JSONValue]) -> [String] {
        content.flatMap { block in
            if let id = imageID(block) { return [id] }
            return block["content"]?.arrayValue.map { imageIDs(in: $0) } ?? []
        }
    }
}

/// A tool call the model asked for.
nonisolated struct ToolUse: Sendable, Equatable, Identifiable {
    var id: String
    var name: String
    var input: JSONValue

    init?(_ block: JSONValue) {
        guard block["type"]?.stringValue == "tool_use", let id = block["id"]?.stringValue,
            let name = block["name"]?.stringValue
        else { return nil }
        self.id = id
        self.name = name
        input = block["input"] ?? [:]
    }
}

/// What a tool gave back.
nonisolated struct ToolResult: Sendable, Equatable {
    var content: [JSONValue]
    var isError = false

    static func text(_ text: String) -> ToolResult { ToolResult(content: [ContentBlock.text(text)]) }
    static func json(_ value: JSONValue) -> ToolResult { text(value.text) }
    static func error(_ message: String) -> ToolResult {
        ToolResult(content: [ContentBlock.text(message)], isError: true)
    }
}
