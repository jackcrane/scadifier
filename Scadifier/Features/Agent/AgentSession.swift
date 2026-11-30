import Foundation

/// One run: from a message of the user's until the assistant stops. The loop lives
/// here, in the app, because the compiler, renderer and editor do.
final class AgentSession {
    struct Limits {
        var turns = 40
        /// The share of the model's context past which a thread is full.
        var contextShare = 0.7
    }

    struct Setup {
        var model: AgentModelInfo
        var system: String
        var tools: [JSONValue]
        var limits = Limits()
    }

    enum Input {
        /// `markup` is what the user drew on the model, if anything.
        case message(
            String,
            images: [Data],
            markup: MarkupCapture? = nil,
            documents: [AttachedDocument] = []
        )
        case answers(JSONValue)
        /// The answer to a request to mark up the model; `nil` if the user would not.
        case markup(MarkupCapture?)
        /// Asks the model again, for a call the usage limit refused.
        case retry
    }

    struct Progress {
        var costMicroUSD = 0
        var inputTokens = 0
        var outputTokens = 0
        /// How much of the context the last request filled.
        var contextTokens = 0
    }

    private(set) var thread: LocalThread
    private(set) var progress = Progress()
    private let backend: any AgentBackend
    private let tools: AgentTools
    private let project: any AgentProject
    private let cache: ThreadCache
    private let setup: Setup
    private var runID: String?
    private var trace = AgentTrace()
    private var turnCount = 0
    private var toolCount = 0

    var onChange: (LocalThread) -> Void = { _ in }
    var onStream: (StreamAccumulator?) -> Void = { _ in }
    var onStatus: (String?) -> Void = { _ in }

    init(
        thread: LocalThread,
        backend: any AgentBackend,
        tools: AgentTools,
        project: any AgentProject,
        cache: ThreadCache,
        setup: Setup
    ) {
        self.thread = thread
        self.backend = backend
        self.tools = tools
        self.project = project
        self.cache = cache
        self.setup = setup
    }

    /// Tools that stop the run to wait for the user.
    nonisolated static let questionTools: Set<String> = ["ask_user", "request_markup"]

    /// The question waiting for an answer, if the thread ends in one.
    static func pendingQuestion(in messages: [AgentMessage]) -> ToolUse? {
        guard let index = messages.lastIndex(where: { !$0.toolUses.isEmpty }) else { return nil }
        let after = messages[(index + 1)...]
        // A later turn of the model means the question was dealt with.
        guard !after.contains(where: { $0.role == .assistant && !$0.incomplete }) else { return nil }
        let answered = Set(after.flatMap(\.answeredToolIDs))
        return messages[index].toolUses.first { questionTools.contains($0.name) && !answered.contains($0.id) }
    }

    /// Runs to the end. Throws what stopped it, with the thread left valid.
    @discardableResult
    func run(_ input: Input) async throws -> String {
        let question = Self.pendingQuestion(in: thread.messages)
        repair(except: question?.id)
        // A retry adds nothing: the conversation already ends with what to answer.
        var message: AgentMessage?
        if case .retry = input {} else { message = userMessage(input, question: question) }
        if let message { thread.messages.append(message) }
        // Answering a question carries the same task on, as a retry does: what it
        // started from stays.
        if question != nil || message == nil,
            let start = thread.checkpoints.first(where: { $0.id == thread.runStartCheckpoint })
        {
            tools.baseline = start.text
            tools.firstChange = start.changes ?? tools.changes.count
            tools.checkpoint()
        } else {
            thread.runStartCheckpoint = tools.checkpoint()
            tools.baseline = project.projectText
        }
        trace = AgentTrace(link: thread.waitingTrace)
        thread.waitingTrace = nil
        trace.set("gen_ai.conversation.id", .string(thread.summary.id))
        trace.set("gen_ai.request.model", .string(setup.model.id))
        thread.summary.model = setup.model.id
        saveThread()

        var outcome = "error"
        var pending: String?
        let runID: String
        do {
            var claimed = thread
            runID = try await backend.start(&claimed, model: setup.model.id)
            thread.isOnServer = claimed.isOnServer
        } catch {
            // Nothing was sent, so the message is not part of the conversation.
            thread.messages.removeAll { $0.id == message?.id }
            saveThread()
            throw error
        }
        self.runID = runID
        trace.set("scadifier.run.id", .string(runID))
        tools.trace = trace
        let heartbeat = Task { [backend] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if !Task.isCancelled { await backend.heartbeat(runID) }
            }
        }
        defer {
            heartbeat.cancel()
            onStream(nil)
            onStatus(nil)
        }
        do {
            try await push()
            (outcome, pending) = try await loop()
        } catch is CancellationError {
            await finish("cancelled", pending: nil)
            return "cancelled"
        } catch AgentClient.Failure.quota {
            // The server refuses the first call past the user's limit.
            note(
                String(localized: "Stopped: you've reached your usage limit."),
                reason: ContentBlock.usageLimit
            )
            await finish("limit", pending: nil)
            return "limit"
        } catch {
            await finish("error", pending: nil)
            throw error
        }
        await finish(outcome, pending: pending)
        return outcome
    }

    /// Records the end, even for a run that was cancelled.
    private func finish(_ outcome: String, pending: String?) async {
        repair(except: pending)
        thread.lastText = project.projectText
        thread.summary.lastOutcome = outcome
        thread.summary.runState = pending == nil ? "idle" : "awaiting_user"
        trace.set("scadifier.run.outcome", .string(outcome))
        trace.set("scadifier.run.turns", .int(turnCount))
        trace.set("scadifier.run.tool_calls", .int(toolCount))
        trace.set("gen_ai.usage.input_tokens", .int(progress.inputTokens))
        trace.set("gen_ai.usage.output_tokens", .int(progress.outputTokens))
        trace.set("scadifier.cost.usd", .double(Double(progress.costMicroUSD) / 1_000_000))
        trace.endRoot()
        // A trace never stays open while a person thinks: the next run links to it.
        if pending != nil { thread.waitingTrace = trace.reference }
        saveThread()
        guard let runID else { return }
        // A task of its own, which the cancellation does not reach.
        await Task {
            try? await push()
            await backend.end(
                runID,
                outcome: outcome,
                pendingToolUseID: pending,
                stats: [
                    "cost_micro_usd": .int(progress.costMicroUSD), "input_tokens": .int(progress.inputTokens),
                    "output_tokens": .int(progress.outputTokens),
                ]
            )
            await export()
        }.value
    }

    private func export() async {
        if let spans = trace.export() { await backend.export(spans) }
    }

    private func push() async throws {
        guard let runID else { return }
        var copy = thread
        defer {
            // Keep the sequence numbers given, even if a later batch failed.
            thread = copy
            saveThread()
        }
        try await backend.push(&copy, runID: runID)
    }

    private func saveThread() {
        thread.checkpoints = tools.checkpoints
        thread.fileChanges = tools.changes.isEmpty ? nil : tools.changes
        thread.summary.updatedAt = .now
        thread.summary.messageCount = thread.messages.count
        if let answer = thread.messages.last(where: { $0.role == .assistant }),
            let text = answer.content.last(where: { $0["type"]?.stringValue == "text" })?["text"]?.stringValue
        {
            thread.summary.snippet = String(text.prefix(140))
        }
        cache.save(thread)
        onChange(thread)
    }

    private func append(_ message: AgentMessage) {
        var message = message
        message.runID = runID
        thread.messages.append(message)
        saveThread()
    }

    private func note(_ text: String, reason: String? = nil) {
        var block = ContentBlock.text(text)
        block["reason"] = reason.map(JSONValue.string)
        append(AgentMessage(role: .user, content: [block], kind: .systemNote))
    }

    /// Answers any call left without one, as after a crash.
    private func repair(except question: String?) {
        guard let index = thread.messages.lastIndex(where: { !$0.toolUses.isEmpty }) else { return }
        let answered = Set(thread.messages[(index + 1)...].flatMap(\.answeredToolIDs))
        let missing = thread.messages[index].toolUses.map(\.id).filter {
            !answered.contains($0) && $0 != question
        }
        guard !missing.isEmpty else { return }
        thread.messages.append(AgentMessage(role: .user, content: missing.map(ModelHistory.interrupted)))
        saveThread()
    }

    private func userMessage(_ input: Input, question: ToolUse?) -> AgentMessage {
        var content: [JSONValue] = []
        func image(_ data: Data) -> JSONValue { ContentBlock.image(cache.store(image: data)) }
        func answer(_ blocks: [JSONValue]) {
            if let question { content.append(ContentBlock.toolResult(question.id, blocks)) }
        }
        switch input {
        case .retry:
            break
        case .answers(let answers):
            answer([ContentBlock.text(answers.text)])
            content.append(ContentBlock.text(context()))
        case .markup(let capture):
            if let capture {
                answer([image(capture.image), ContentBlock.text(capture.note)])
            } else {
                answer([ContentBlock.text("The user chose not to mark up the model.")])
            }
            content.append(ContentBlock.text(context()))
        case .message(let text, let images, var markup, let documents):
            if question?.name == "request_markup", let capture = markup {
                // What was asked for, with words to go with it.
                answer([
                    image(capture.image), ContentBlock.text(capture.note),
                    ContentBlock.text("The user also wrote: \(text)"),
                ])
                markup = nil
            } else {
                answer([ContentBlock.text("The user dismissed the question and instead wrote: \(text)")])
            }
            content.append(ContentBlock.text(context()))
            content += images.map(image)
            content += documents.map {
                ContentBlock.document(cache.store(image: $0.data), title: $0.name)
            }
            if let markup {
                content.append(image(markup.image))
                // Tagged as context, so the conversation shows the picture and not this.
                content.append(
                    ContentBlock.text(
                        "\(ContentBlock.contextTag)\n<markup>\(markup.note)</markup>\n</scadifier_context>"
                    )
                )
            }
            content.append(ContentBlock.text(text))
        }
        return AgentMessage(role: .user, content: content)
    }

    /// What is true right now, sent with each message rather than in the system
    /// prompt, which must not change if it is to be cached.
    private func context() -> String {
        let text = project.projectText
        let folder = project.folder
        let file = folder?.activePath ?? ProjectText.path
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        var selection = ""
        if let selected = project.projectSelection {
            selection = """
                  <editor>
                    <selection file="\(file)" lines="\(selected.lines.lowerBound)-\(selected.lines.upperBound)">\(selected.text.prefix(2000))</selection>
                  </editor>

                """
        }
        let changed = thread.lastText.map { $0 == text ? "false" : "true" } ?? "unknown"
        var resumed = ""
        if let last = thread.messages.last?.createdAt, Date.now.timeIntervalSince(last) >= 3600 {
            let hours = Int(Date.now.timeIntervalSince(last) / 3600)
            resumed = " resumed_after=\"\(hours >= 48 ? "\(hours / 24) days" : "\(hours) hours")\""
        }
        return """
            \(ContentBlock.contextTag)
              <environment>
                <openscad backend="manifold" />
                <app_version>\(version)</app_version>
              </environment>
            \(Self.describe(folder, text: text, revision: project.projectRevision))
            \(selection)  <empty_project>\(text.allSatisfy(\.isWhitespace))</empty_project>
              <thread id="\(thread.summary.id)" turn_count="\(thread.messages.count)"\(resumed) project_changed_since_last_turn="\(changed)" />
            </scadifier_context>
            """
    }

    /// What there is to work on: one file, or a project folder of them.
    private static func describe(_ folder: (any AgentFolder)?, text: String, revision: Int) -> String {
        guard let folder else {
            let lineCount = ProjectText.lines(of: text).count
            return """
                  <project kind="single_file" revision="\(revision)">
                    <active_file>\(ProjectText.path)</active_file>
                    <files>\(ProjectText.path), \(lineCount) lines. There is no project folder: no other files, assets or libraries. convert_to_project can make one.</files>
                  </project>
                """
        }
        let files = folder.files()
        let shown = 100
        var list = files.prefix(shown).map(\.path).joined(separator: ", ")
        if files.count > shown { list += ", and \(files.count - shown) more (see list_files)" }
        return """
              <project kind="folder" name="\(folder.name)" revision="\(revision)">
                <active_file>\(folder.activePath)</active_file>
                <files>\(list)</files>
              </project>
            """
    }

    func request() -> JSONValue {
        var body: [String: JSONValue] = [
            "model": .string(setup.model.id),
            "max_tokens": 32000,
            "stream": true,
            "system": [
                ["type": "text", "text": .string(setup.system), "cache_control": ["type": "ephemeral"]]
            ],
            "tools": .array(setup.tools),
            "messages": .array(ModelHistory.caching(ModelHistory.messages(from: thread.messages))),
        ]
        body.merge(setup.model.fields(forThinking: "standard")) { $1 }
        return .object(body)
    }

    /// Returns the outcome and, if waiting on the user, the question's id.
    private func loop() async throws -> (String, String?) {
        var reminded = false
        for _ in 0..<setup.limits.turns {
            try Task.checkCancellation()
            onStatus(nil)
            let answer = try await turn()
            try await push()

            let calls = answer.message.toolUses
            if calls.isEmpty {
                if answer.stopReason == "refusal" {
                    note(String(localized: "The model declined to answer."))
                    return ("error", nil)
                }
                if answer.stopReason == "max_tokens" {
                    note(String(localized: "The answer was cut off."))
                    return ("limit", nil)
                }
                // Changes are not done until finish_task has checked them.
                if tools.changedFiles, !reminded {
                    reminded = true
                    append(
                        AgentMessage(
                            role: .user,
                            content: [
                                ContentBlock.text(
                                    "\(ContentBlock.contextTag)You changed files. Verify, then call finish_task.</scadifier_context>"
                                )
                            ]
                        )
                    )
                    continue
                }
                return (tools.changedFiles ? "unverified" : "finished", nil)
            }

            var results: [JSONValue] = []
            var question: ToolUse?
            var finished = false
            for call in calls {
                if answer.stopReason == "max_tokens" {
                    results.append(
                        ContentBlock.toolResult(
                            call.id,
                            [ContentBlock.text("The call was cut off. Make it smaller.")],
                            isError: true
                        )
                    )
                } else if Self.questionTools.contains(call.name), question == nil, !finished {
                    let isAsking =
                        call.name == "ask_user"
                        ? call.input["questions"]?.arrayValue?.isEmpty == false
                        : call.input["message"]?.stringValue?.isEmpty == false
                    if isAsking {
                        question = call
                        var span = trace.span("execute_tool \(call.name)")
                        span.attributes = [
                            "gen_ai.tool.name": .string(call.name), "gen_ai.tool.call.id": .string(call.id),
                            "scadifier.human_wait": true,
                        ]
                        trace.end(span)
                    } else {
                        results.append(
                            ContentBlock.toolResult(
                                call.id,
                                [ContentBlock.text("The question is empty.")],
                                isError: true
                            )
                        )
                    }
                } else if Task.isCancelled {
                    results.append(
                        ContentBlock.toolResult(
                            call.id,
                            [ContentBlock.text("Cancelled by user")],
                            isError: true
                        )
                    )
                } else {
                    onStatus(call.name)
                    toolCount += 1
                    var span = trace.span("execute_tool \(call.name)")
                    tools.span = span
                    let result = await tools.run(call)
                    span.failed = result.isError
                    span.attributes = [
                        "gen_ai.tool.name": .string(call.name), "gen_ai.tool.call.id": .string(call.id),
                        "scadifier.tool.outcome": result.isError ? "error" : "ok",
                        "scadifier.tool.input_bytes": .int(call.input.data().count),
                        "scadifier.tool.output_bytes": .int(JSONValue.array(result.content).data().count),
                    ]
                    if call.name == "finish_task" {
                        span.attributes["scadifier.gate.accepted"] = .bool(!result.isError)
                    }
                    trace.end(span)
                    results.append(ContentBlock.toolResult(call.id, result.content, isError: result.isError))
                    if call.name == "finish_task", !result.isError { finished = true }
                }
            }
            if !results.isEmpty { append(AgentMessage(role: .user, content: results)) }
            try Task.checkCancellation()
            try await push()

            await export()
            if let question { return ("awaiting_user", question.id) }
            if finished { return (tools.isUnverified ? "unverified" : "finished", nil) }
            if Double(progress.contextTokens) > setup.limits.contextShare * Double(setup.model.contextWindow)
            {
                note(String(localized: "This conversation is full. Start a new one."))
                return ("limit", nil)
            }
        }
        note(String(localized: "Stopped after the most turns one run may take. Send a message to continue."))
        return ("limit", nil)
    }

    private func turn() async throws -> (message: AgentMessage, stopReason: String?) {
        guard let runID else { throw CancellationError() }
        let latest = Latest()
        turnCount += 1
        var span = trace.span("chat \(setup.model.id)", isClient: true)
        span.attributes = [
            "gen_ai.request.model": .string(setup.model.id), "scadifier.turn.index": .int(turnCount),
        ]
        var retries = 0
        var firstToken: Date?
        defer {
            span.attributes["scadifier.retries"] = .int(retries)
            if let firstToken {
                span.attributes["scadifier.ttft_ms"] = .int(
                    Int(firstToken.timeIntervalSince(span.start) * 1000)
                )
            }
            trace.end(span)
        }
        let stream: StreamAccumulator
        do {
            stream = try await backend.turn(
                request(),
                threadID: thread.summary.id,
                runID: runID,
                traceparent: trace.traceparent(span)
            ) { [weak self] attempt in
                await latest.retried()
                await self?.retrying(attempt)
            } update: { [weak self] value in
                await latest.set(value)
                await self?.streamed(value)
            }
        } catch {
            span.failed = true
            retries = await latest.retries
            keepPartial(await latest.value)
            throw error
        }
        onStream(nil)
        record(stream.usage)
        retries = await latest.retries
        firstToken = await latest.firstToken
        span.attributes["scadifier.stop_reason"] = stream.stopReason.map(JSONValue.string)
        span.failed = !stream.isComplete || stream.failure != nil
        guard stream.isComplete, stream.failure == nil else {
            keepPartial(stream)
            throw AgentClient.Failure.interrupted(
                stream.failure ?? String(localized: "The response was interrupted.")
            )
        }
        var message = AgentMessage(role: .assistant, content: stream.content)
        message.model = setup.model.id
        message.usage = stream.usage
        append(message)
        return (message, stream.stopReason)
    }

    /// Words that arrived are kept for the user, and never sent back to the model.
    private func keepPartial(_ stream: StreamAccumulator?) {
        onStream(nil)
        guard let content = stream?.partialContent, !content.isEmpty else { return }
        var message = AgentMessage(role: .assistant, content: content)
        message.incomplete = true
        append(message)
    }

    private func streamed(_ value: StreamAccumulator) {
        onStream(value)
    }

    private func retrying(_ attempt: Int) {
        onStatus("retrying")
    }

    private func record(_ usage: JSONValue?) {
        guard let usage else { return }
        func count(_ key: String) -> Int { usage[key]?.intValue ?? 0 }
        let input =
            count("input_tokens") + count("cache_read_input_tokens") + count("cache_creation_input_tokens")
        progress.inputTokens += input
        progress.contextTokens = input
        progress.outputTokens += count("output_tokens")
        progress.costMicroUSD += count("cost_micro_usd")
        thread.summary.costMicroUSD += count("cost_micro_usd")
        thread.summary.tokens = (thread.summary.tokens ?? 0) + input + count("output_tokens")
    }

    private actor Latest {
        var value: StreamAccumulator?
        var firstToken: Date?
        var retries = 0

        func set(_ new: StreamAccumulator) {
            if !new.content.isEmpty, firstToken == nil { firstToken = .now }
            value = new
        }

        func retried() { retries += 1 }
    }
}
