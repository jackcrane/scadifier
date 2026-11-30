import Foundation

/// One thing shown in the conversation. All of it is read from the messages, so a
/// reopened conversation looks as it did.
struct TranscriptItem: Identifiable, Equatable {
    enum Content: Equatable {
        case user(String, images: [String], documents: [String])
        case assistant(String, interrupted: Bool)
        case tool(name: String, title: String, detail: String, images: [String], failed: Bool, running: Bool)
        /// A question; `answer` is `nil` while it waits.
        case question(ToolUse, answer: String?)
        /// A request to draw on the model; `isAnswered` once it is over.
        case markupRequest(ToolUse, images: [String], isAnswered: Bool)
        case finish(ToolUse, unverified: Bool, added: Int, removed: Int)
        case note(String)
        /// A run the usage limit stopped.
        case usageLimit(String)
    }

    var id: String
    var content: Content

    static func items(from messages: [AgentMessage]) -> [TranscriptItem] {
        var results: [String: JSONValue] = [:]
        for message in messages where message.role == .user {
            for block in message.content {
                if let id = block["tool_use_id"]?.stringValue { results[id] = block }
            }
        }

        var items: [TranscriptItem] = []
        for message in messages {
            if message.kind == .systemNote {
                let text = message.content.compactMap { $0["text"]?.stringValue }.joined(separator: "\n")
                let isLimit = message.content.contains {
                    $0["reason"]?.stringValue == ContentBlock.usageLimit
                }
                items.append(
                    TranscriptItem(id: message.id, content: isLimit ? .usageLimit(text) : .note(text))
                )
                continue
            }
            switch message.role {
            case .user:
                let text = message.content
                    .compactMap { $0["type"]?.stringValue == "text" ? $0["text"]?.stringValue : nil }
                    .filter { !$0.hasPrefix(ContentBlock.contextTag) }
                    .joined(separator: "\n")
                let images = message.content.compactMap(ContentBlock.imageID)
                let documents = message.content.compactMap(ContentBlock.documentTitle)
                if !text.isEmpty || !images.isEmpty || !documents.isEmpty {
                    items.append(
                        TranscriptItem(
                            id: message.id,
                            content: .user(text, images: images, documents: documents)
                        )
                    )
                }
            case .assistant:
                for (index, block) in message.content.enumerated() {
                    let id = "\(message.id)-\(index)"
                    if let call = ToolUse(block) {
                        items.append(
                            TranscriptItem(id: id, content: content(for: call, result: results[call.id]))
                        )
                    } else if let text = block["text"]?.stringValue, !text.isEmpty {
                        items.append(
                            TranscriptItem(id: id, content: .assistant(text, interrupted: message.incomplete))
                        )
                    }
                }
            }
        }
        return items
    }

    private static func content(for call: ToolUse, result: JSONValue?) -> Content {
        let blocks = result?["content"]?.arrayValue ?? []
        let text = blocks.compactMap { $0["text"]?.stringValue }.joined(separator: "\n")
        let failed = result?["is_error"]?.boolValue == true
        if call.name == "ask_user" { return .question(call, answer: result == nil ? nil : text) }
        if call.name == "request_markup" {
            return .markupRequest(call, images: ContentBlock.fileIDs(in: blocks), isAnswered: result != nil)
        }
        if call.name == "finish_task", result != nil, !failed {
            let answer = try? JSONValue.parse(Data(text.utf8))
            return .finish(
                call,
                unverified: answer?["unverified"]?.boolValue == true,
                added: answer?["lines_added"]?.intValue ?? 0,
                removed: answer?["lines_removed"]?.intValue ?? 0
            )
        }
        return .tool(
            name: call.name,
            title: title(of: call, result: text, failed: failed),
            detail: text,
            images: ContentBlock.fileIDs(in: blocks),
            failed: failed,
            running: result == nil
        )
    }

    static func title(of call: ToolUse, result: String, failed: Bool) -> String {
        let path = call.input["path"]?.stringValue ?? ProjectText.path
        switch call.name {
        case "list_files": return String(localized: "Listed files")
        case "read_file": return String(localized: "Read \(path)")
        case "write_file": return String(localized: "Wrote \(path)")
        case "edit_file":
            var added = 0
            var removed = 0
            for edit in call.input["edits"]?.arrayValue ?? [] {
                added += ProjectText.lines(of: edit["new_string"]?.stringValue ?? "").count
                removed += ProjectText.lines(of: edit["old_string"]?.stringValue ?? "").count
            }
            return String(localized: "Edited \(path) (+\(added) −\(removed))")
        case "compile_model":
            return result.contains("\"status\":\"ok\"")
                ? String(localized: "Compiled the model") : String(localized: "Compiled: errors")
        case "render_views":
            return String(localized: "Rendered \(call.input["views"]?.arrayValue?.count ?? 0) views")
        case "inspect_geometry":
            let checks = (try? JSONValue.parse(Data(result.utf8)))?["checks"]?.arrayValue ?? []
            let passed = checks.count { $0["pass"]?.boolValue == true }
            return checks.isEmpty
                ? String(localized: "Measured geometry")
                : String(localized: "Checked geometry: \(passed)/\(checks.count) passed")
        case "open_file": return String(localized: "Opened \(path)")
        case "move_file":
            let destination = call.input["new_path"]?.stringValue ?? ""
            return String(localized: "Moved \(path) to \(destination)")
        case "validate_project": return String(localized: "Validated the project")
        case "convert_to_project":
            return failed
                ? String(localized: "Not converted to a project")
                : String(localized: "Converted to a project")
        case "lookup_reference":
            return String(localized: "Looked up “\(call.input["query"]?.stringValue ?? "")”")
        case "update_plan": return String(localized: "Updated the plan")
        case let name where name.hasPrefix("git_"): return Self.gitSummary(call, failed: failed)
        case "revert_to_checkpoint": return String(localized: "Went back to a checkpoint")
        case "finish_task":
            return failed ? String(localized: "Not finished yet") : String(localized: "Finishing")
        default: return call.name
        }
    }
}

extension TranscriptItem {
    fileprivate static func gitSummary(_ call: ToolUse, failed: Bool) -> String {
        func value(_ key: String) -> String { call.input[key]?.stringValue ?? "" }
        let action = value("action")
        guard !failed else { return String(localized: "Git: that didn't work") }
        switch call.name {
        case "git_status": return String(localized: "Checked git status")
        case "git_log": return String(localized: "Read the history")
        case "git_diff": return String(localized: "Compared changes")
        case "git_init": return String(localized: "Initialized a repository")
        case "git_commit": return String(localized: "Committed: \(value("message"))")
        case "git_branch":
            return switch action {
            case "create": String(localized: "Created the branch \(value("name"))")
            case "switch": String(localized: "Switched to \(value("name"))")
            case "rename": String(localized: "Renamed \(value("name")) to \(value("new_name"))")
            default: String(localized: "Deleted the branch \(value("name"))")
            }
        case "git_merge":
            return call.input["abort"]?.boolValue == true
                ? String(localized: "Aborted the merge") : String(localized: "Merged \(value("branch"))")
        case "git_resolve": return String(localized: "Resolved \(value("path"))")
        case "git_restore": return String(localized: "Restored \(value("path"))")
        case "git_remote": return String(localized: "Updated the remote")
        case "git_sync":
            return switch action {
            case "push": String(localized: "Pushed")
            case "pull": String(localized: "Pulled")
            default: String(localized: "Fetched")
            }
        default: return call.name
        }
    }
}
