import Foundation
import SwiftUI
import Testing

@testable import Scadifier

private final class StubProject: AgentProject {
    var projectText = "cube(10);\n"
    var projectRevision = 0
    var projectSelection: (lines: ClosedRange<Int>, text: String)?

    func replaceProject(with text: String) {
        projectText = text
        projectRevision += 1
    }
}

private struct LoggedInStore: CredentialStoring {
    func load() -> AccountCredentials? { AccountCredentials(refreshToken: "r", accessToken: "a") }
    func save(_ credentials: AccountCredentials) throws {}
    func delete() {}
}

/// Plays back scripted turns of the model, with no server.
private final class ScriptedBackend: AgentBackend {
    var turns: [[JSONValue]]
    private(set) var requests: [JSONValue] = []
    private(set) var ended: [String] = []
    private(set) var exported: [JSONValue] = []
    /// How many turns the user's limit allows; the server refuses any after.
    var turnsWithinLimit = Int.max

    init(_ turns: [[JSONValue]]) {
        self.turns = turns
    }

    func start(_ thread: inout LocalThread, model: String) async throws -> String { "run" }
    func push(_ thread: inout LocalThread, runID: String) async throws {}
    func heartbeat(_ runID: String) async {}
    func export(_ spans: JSONValue) async {
        exported.append(spans)
    }
    func end(_ runID: String, outcome: String, pendingToolUseID: String?, stats: JSONValue) async {
        ended.append(outcome)
    }

    func turn(
        _ body: JSONValue,
        threadID: String,
        runID: String,
        traceparent: String,
        retrying: @escaping @Sendable (Int) async -> Void,
        update: @escaping @Sendable (StreamAccumulator) async -> Void
    ) async throws -> StreamAccumulator {
        requests.append(body)
        if requests.count > turnsWithinLimit {
            throw AgentClient.Failure.quota("You've reached your usage limit.")
        }
        let blocks = turns.isEmpty ? [ContentBlock.text("Done.")] : turns.removeFirst()
        var message = StreamAccumulator()
        for block in blocks {
            let event: JSONValue = ["type": "content_block_start", "content_block": block]
            message.receive(SSEParser.Event(name: "", data: event.text))
        }
        let reason = blocks.contains { $0["type"] == "tool_use" } ? "tool_use" : "end_turn"
        let delta: JSONValue = ["type": "message_delta", "delta": ["stop_reason": .string(reason)]]
        message.receive(SSEParser.Event(name: "", data: delta.text))
        message.receive(SSEParser.Event(name: "", data: #"{"type":"message_stop"}"#))
        return message
    }
}

private func call(_ id: String, _ name: String, _ input: JSONValue) -> JSONValue {
    ["type": "tool_use", "id": .string(id), "name": .string(name), "input": input]
}

@Suite(.quick(.seconds(5)))
struct AgentSessionTests {
    private let project = StubProject()
    private let cache = ThreadCache(
        root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    )

    private func session(_ backend: ScriptedBackend, thread: LocalThread? = nil) -> AgentSession {
        let model = AgentModelInfo(wire: ["id": "m", "display_name": "M"])!
        return AgentSession(
            thread: thread
                ?? LocalThread(
                    summary: ThreadSummary(id: UUID().uuidString, model: "m", thinkingLevel: "standard")
                ),
            backend: backend,
            tools: AgentTools(project: project, compiler: nil, renderer: nil, cache: cache),
            project: project,
            cache: cache,
            setup: .init(model: model, system: "s", tools: [])
        )
    }

    private func results(_ message: AgentMessage) -> [String] { message.answeredToolIDs }

    @Test func answersAllCallsInOneMessageInOrder() async throws {
        let backend = ScriptedBackend([
            [call("a", "read_file", ["path": "main.scad"]), call("b", "read_file", ["path": "nope"])]
        ])
        let session = session(backend)
        #expect(try await session.run(.message("hi", images: [])) == "finished")
        #expect(results(session.thread.messages[2]) == ["a", "b"])
        #expect(session.thread.messages[2].content[1]["is_error"] == true)
    }

    @Test func waitsForAnAnswerAndResumes() async throws {
        let backend = ScriptedBackend([
            [call("q", "ask_user", ["questions": [["id": "w", "question": "Width?", "kind": "number"]]])]
        ])
        let first = session(backend)
        #expect(
            try await first.run(.message("hook", images: [])) == "awaiting_user"
        )
        #expect(AgentSession.pendingQuestion(in: first.thread.messages)?.id == "q")

        let second = session(backend, thread: first.thread)
        try await second.run(.message("40 mm", images: []))
        #expect(AgentSession.pendingQuestion(in: second.thread.messages) == nil)
        let answer = second.thread.messages[2].content[0]
        #expect(answer["tool_use_id"] == "q")
        #expect(answer["content"]?.text.contains("dismissed the question") == true)
    }

    @Test func doesNotLetUncheckedChangesPassAsFinished() async throws {
        let edit = call(
            "e",
            "edit_file",
            ["path": "main.scad", "edits": [["old_string": "10", "new_string": "20"]]]
        )
        let finish = { (id: String) in [call(id, "finish_task", ["summary": "Bigger."])] }
        let backend = ScriptedBackend([[edit], finish("f1"), finish("f2"), finish("f3"), finish("f4")])
        let session = session(backend)
        #expect(
            try await session.run(.message("bigger", images: [])) == "unverified"
        )
        #expect(project.projectText == "cube(20);\n")
        #expect(backend.ended == ["unverified"])
    }

    @Test func stopsTheRunWhenTheUsageLimitIsReached() async throws {
        let backend = ScriptedBackend([
            [
                ContentBlock.text("I'll read the model first."),
                call("a", "read_file", ["path": "main.scad"]),
            ]
        ])
        backend.turnsWithinLimit = 1
        let session = session(backend)

        // Not an error: the run ends as one that met a limit does.
        #expect(try await session.run(.message("Make it hollow", images: [])) == "limit")
        #expect(backend.ended == ["limit"])
        #expect(backend.requests.count == 2)
        // What was done before the limit is kept, and the conversation says why it stopped.
        #expect(results(session.thread.messages[2]) == ["a"])
        let last = try #require(session.thread.messages.last)
        #expect(last.kind == .systemNote)
        #expect(last.content.first?["text"] == "Stopped: you've reached your usage limit.")

        snapshot(session.thread, as: "usage-limit")
        snapshot(session.thread, as: "usage-limit-topped-up", toppedUp: true)
    }

    @Test func sendsAgainWithoutRepeatingTheMessage() async throws {
        let backend = ScriptedBackend([])
        backend.turnsWithinLimit = 0
        let first = session(backend)
        #expect(try await first.run(.message("Make it hollow", images: [])) == "limit")

        backend.turnsWithinLimit = .max
        let second = session(backend, thread: first.thread)
        #expect(try await second.run(.retry) == "finished")
        #expect(second.thread.messages.map(\.kind).count { $0 == .systemNote } == 1)
        // The model is asked the same thing: the note is not part of it, nor is anything new.
        #expect(backend.requests[1]["messages"] == backend.requests[0]["messages"])
    }

    /// Draws the conversation to a picture, if `SCADIFIER_SNAPSHOTS` asks for them.
    private func snapshot(_ thread: LocalThread, as name: String, toppedUp: Bool = false) {
        guard let prefix = ProcessInfo.processInfo.environment["SCADIFIER_SNAPSHOTS"] else { return }
        let account = AccountModel(client: nil, store: LoggedInStore())
        let model = AgentModel(project: project, account: account)
        model.show(thread, using: AgentModelInfo(wire: ["id": "m", "display_name": "M"])!)
        if toppedUp { model.closedTopUp() }
        let view = NSHostingView(
            rootView: VStack(alignment: .leading, spacing: ChatStyle.gap) {
                ForEach(TranscriptItem.items(from: thread.messages)) {
                    TranscriptRowView(item: $0, model: model)
                }
            }
            .padding(12)
            .frame(width: 300)
            .background(Color(nsColor: .windowBackgroundColor))
        )
        view.frame.size = view.fittingSize
        let window = NSWindow(
            contentRect: view.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let file = URL.temporaryDirectory.appendingPathComponent("\(prefix)-\(name).png")
        try? bitmap.representation(using: .png, properties: [:])?.write(to: file)
        print("Snapshot: \(file.path)")
    }

    @Test func keepsThinkingBlocksAsTheyCame() async throws {
        let thinking: JSONValue = ["type": "thinking", "thinking": "t", "signature": "sig"]
        let backend = ScriptedBackend([[thinking, call("a", "list_files", [:])]])
        try await session(backend).run(.message("hi", images: []))
        let sent = try #require(backend.requests.last?["messages"]?.arrayValue)
        #expect(sent[1]["content"]?.arrayValue?.first == thinking)
    }

    @Test func sendsAnAttachedPDFAsADocument() async throws {
        let backend = ScriptedBackend([])
        let session = session(backend)
        let pdf = AttachedDocument(name: "drawing.pdf", data: Data("%PDF-1.7".utf8))
        try await session.run(.message("make this", images: [], documents: [pdf]))
        let content = session.thread.messages[0].content
        #expect(content.compactMap(ContentBlock.documentTitle) == ["drawing.pdf"])
        #expect(ContentBlock.fileIDs(in: content).count == 1)
        #expect(content.compactMap(ContentBlock.imageID).isEmpty)
    }

    @Test func waitsForMarkupAndAnswersWithThePicture() async throws {
        let backend = ScriptedBackend([[call("m", "request_markup", ["message": "Circle the face."])]])
        let first = session(backend)
        #expect(try await first.run(.message("hole", images: [])) == "awaiting_user")
        #expect(AgentSession.pendingQuestion(in: first.thread.messages)?.name == "request_markup")

        let second = session(backend, thread: first.thread)
        try await second.run(.markup(MarkupCapture(image: Data("png".utf8), note: "Stroke 1: top face.")))
        let answer = second.thread.messages[2].content[0]
        #expect(answer["tool_use_id"] == "m")
        #expect(ContentBlock.fileIDs(in: [answer]).count == 1)
        #expect(answer["content"]?.text.contains("Stroke 1") == true)
    }

    @Test func tracesTheRunAndItsToolsWithoutTheirContent() async throws {
        let backend = ScriptedBackend([[call("a", "read_file", ["path": "main.scad"])]])
        try await session(backend).run(.message("secret words", images: []))
        let sent = JSONValue.array(backend.exported).text
        #expect(sent.contains("invoke_agent scadifier-modeler"))
        #expect(sent.contains("execute_tool read_file"))
        #expect(sent.contains("chat m"))
        #expect(!sent.contains("secret words"))
        #expect(!sent.contains("cube(10)"))
    }
}
