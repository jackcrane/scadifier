import Foundation

/// Splits a server-sent event stream into events, a byte at a time.
nonisolated struct SSEParser {
    struct Event: Equatable {
        var name: String
        var data: String
    }

    private var line: [UInt8] = []
    private var name = ""
    private var data: [String] = []

    mutating func push(_ byte: UInt8) -> Event? {
        guard byte == 0x0A else {
            if byte != 0x0D { line.append(byte) }
            return nil
        }
        let text = String(decoding: line, as: UTF8.self)
        line.removeAll(keepingCapacity: true)
        if text.isEmpty {
            defer {
                name = ""
                data = []
            }
            return data.isEmpty ? nil : Event(name: name, data: data.joined(separator: "\n"))
        }
        if text.hasPrefix("event:") {
            name = String(text.dropFirst(6)).trimmingCharacters(in: .whitespaces)
        } else if text.hasPrefix("data:") {
            let value = text.dropFirst(5)
            data.append(String(value.hasPrefix(" ") ? value.dropFirst() : value))
        }
        return nil
    }
}

/// Puts a streamed message back together.
nonisolated struct StreamAccumulator: Sendable {
    private(set) var content: [JSONValue] = []
    private(set) var stopReason: String?
    private(set) var isComplete = false
    private(set) var failure: String?
    /// The API's figures, from its own last event.
    private(set) var usage: JSONValue?
    private var partialInput: [Int: String] = [:]

    mutating func receive(_ event: SSEParser.Event) {
        guard let value = try? JSONValue.parse(Data(event.data.utf8)) else { return }
        switch value["type"]?.stringValue ?? event.name {
        case "content_block_start":
            if let block = value["content_block"] { content.append(block) }
        case "content_block_delta":
            if let index = value["index"]?.intValue, content.indices.contains(index),
                let delta = value["delta"]
            {
                apply(delta, to: index)
            }
        case "content_block_stop":
            if let index = value["index"]?.intValue, let json = partialInput.removeValue(forKey: index),
                content.indices.contains(index)
            {
                // Cut-off input does not parse, and the call is then answered with an error.
                content[index]["input"] = (try? JSONValue.parse(Data(json.utf8))) ?? [:]
            }
        case "message_delta":
            stopReason = value["delta"]?["stop_reason"]?.stringValue ?? stopReason
        case "message_stop":
            isComplete = true
        case "error":
            failure = value["error"]?["message"]?.stringValue ?? "The response failed."
        default:
            if event.name == "scadifier_usage" { usage = value }
        }
    }

    private mutating func apply(_ delta: JSONValue, to index: Int) {
        func append(_ key: String) {
            let added = delta[key]?.stringValue ?? ""
            content[index][key] = .string((content[index][key]?.stringValue ?? "") + added)
        }
        switch delta["type"]?.stringValue {
        case "text_delta": append("text")
        case "thinking_delta": append("thinking")
        case "signature_delta": append("signature")
        case "input_json_delta":
            partialInput[index, default: ""] += delta["partial_json"]?.stringValue ?? ""
        default: break
        }
    }

    /// What is worth keeping from a message that never finished: its words.
    var partialContent: [JSONValue] {
        content.filter { $0["type"]?.stringValue == "text" && $0["text"]?.stringValue?.isEmpty == false }
    }
}
