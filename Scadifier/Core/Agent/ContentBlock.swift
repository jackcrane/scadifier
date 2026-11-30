import Foundation

/// The content blocks the app makes and looks for.
nonisolated enum ContentBlock {
    static let contextTag = "<scadifier_context>"
    /// The `reason` on the note that ends a run the usage limit stopped.
    static let usageLimit = "usage_limit"

    static func text(_ text: String) -> JSONValue {
        ["type": "text", "text": .string(text)]
    }

    /// An image kept by the app and the thread store, not sent inline.
    static func image(_ id: String) -> JSONValue {
        ["type": "image", "source": ["type": "scadifier_image", "image_id": .string(id)]]
    }

    /// A PDF, kept the same way.
    static func document(_ id: String, title: String) -> JSONValue {
        [
            "type": "document", "title": .string(title),
            "source": ["type": "scadifier_image", "image_id": .string(id)],
        ]
    }

    static func documentTitle(_ block: JSONValue) -> String? {
        block["type"]?.stringValue == "document" ? block["title"]?.stringValue : nil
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

    /// Every stored file a message refers to, pictures and PDFs alike, including
    /// those inside tool results.
    static func fileIDs(in content: [JSONValue]) -> [String] {
        content.flatMap { block in
            if let id = block["source"]?["image_id"]?.stringValue { return [id] }
            return block["content"]?.arrayValue.map { fileIDs(in: $0) } ?? []
        }
    }
}

/// A PDF the user attached.
nonisolated struct AttachedDocument: Sendable, Equatable {
    /// The server takes no file larger than this.
    static let maximumBytes = 8 * 1024 * 1024

    var name: String
    var data: Data

    static func isPDF(_ data: Data) -> Bool { data.starts(with: Data("%PDF-".utf8)) }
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
