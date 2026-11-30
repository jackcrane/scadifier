import AppKit
import Observation

/// What a window's assistant panel shows and does. It works on one file at a
/// time, and a conversation about another file can only be read.
@Observable
final class AgentModel {
    struct Run {
        var threadID: String
        var started: Date
        var ended: Date?
    }

    struct Attachment: Identifiable {
        let id = UUID()
        var data: Data
        /// Set for a PDF; the rest are pictures.
        var documentName: String?
    }

    private(set) var thread: LocalThread?
    private(set) var streaming: StreamAccumulator?
    private(set) var status: String?
    /// The last run: whose it was, when it began and, once over, when it ended.
    private(set) var run: Run?
    private(set) var failure: String?
    private(set) var models: [AgentModelInfo] = []
    private(set) var threads: [ThreadSummary] = []
    private(set) var nextCursor: String?
    /// The conversation a run is working on.
    private(set) var runningThreadID: String?
    /// The file that run is changing, which stays so whichever file is in front.
    private(set) var runningFileID: String?
    /// The file in front.
    private(set) var fileID: String?
    /// Every tab is closed, so there is nothing to work on.
    private(set) var hasNoFile = false

    var draft = ""
    var attachments: [Attachment] = []
    var search = ""
    var showsArchived = false

    /// Whether the page for raising the usage limit is up.
    var isIncreasingLimit = false
    /// Whether the page for subscribing is up.
    var isSubscribing = false
    /// Whether the account may use the assistant, by subscription or top-up; `nil`
    /// until it is known.
    private(set) var hasAccess: Bool?
    /// The usage alert that page was closed from, which now offers to send again.
    private(set) var toppedUpNoteID: String?

    /// What the picker shows: an open conversation's model, or the user's choice.
    private(set) var modelID = ""
    @ObservationIgnored private var defaultModelID = ""

    @ObservationIgnored let account: AccountModel
    /// Called when the assistant replaces most of the document.
    @ObservationIgnored var onRewrite: () -> Void = {}
    /// The window's 3D view, which can be drawn on.
    var viewer: ViewerModel?
    @ObservationIgnored private var project: any AgentProject
    /// What the run is changing.
    @ObservationIgnored private var runningProject: (any AgentProject)?
    /// Other names the file in front answers to: those of its project's files.
    private var alsoAccepted: Set<String> = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var session: AgentSession?

    init(project: any AgentProject, account: AccountModel = .shared) {
        self.project = project
        self.account = account
    }

    #if DEBUG
        /// Puts up a conversation with no server, for tests that draw one.
        func show(_ thread: LocalThread, using model: AgentModelInfo) {
            self.thread = thread
            models = [model]
            modelID = model.id
        }
    #endif

    /// Turns to another file, or to the same one under a new identity.
    func attach(
        project: any AgentProject,
        fileID: String?,
        alsoAccepting others: Set<String> = [],
        viewer: ViewerModel
    ) {
        hasNoFile = fileID == nil
        self.project = project
        self.fileID = fileID
        alsoAccepted = others
        self.viewer = viewer
    }

    /// The conversation can be read but not added to.
    var isLocked: Bool { hasNoFile || isFromOtherFile }

    /// The conversation shown was begun on another file than the one in front.
    var isFromOtherFile: Bool {
        // Read first, so that views follow a change of file whatever the answer.
        let current = fileID
        let others = alsoAccepted
        guard let current, let made = thread?.summary.fileID else { return false }
        return made != current && !others.contains(made)
    }

    func isWorking(on tab: DocumentTab) -> Bool {
        (runningProject as? WorkspaceAgentProject)?.tab === tab
    }

    /// The user's own pick, which new conversations start with from now on.
    func chooseModel(_ id: String) {
        modelID = id
        UserDefaults.standard.set(id, forKey: PreferenceKey.agentModel)
    }

    /// The last pick if it is still offered, otherwise the server's default.
    private var preferredModelID: String {
        let chosen = UserDefaults.standard.string(forKey: PreferenceKey.agentModel)
        return models.first { $0.id == chosen }?.id ?? defaultModelID
    }

    var model: AgentModelInfo? { models.first { $0.id == modelID } }
    var isRunning: Bool { runningThreadID != nil }
    var isShowingRunningThread: Bool { isRunning && thread?.summary.id == runningThreadID }

    /// Another Mac is running this conversation, so it can only be read.
    var runningElsewhere: String? {
        guard let summary = thread?.summary, summary.runState == "running",
            summary.runDeviceID != nil, summary.runDeviceID != AgentDevice.id
        else { return nil }
        return summary.runDeviceName ?? String(localized: "another Mac")
    }

    var canSend: Bool {
        account.isLoggedIn && !isRunning && runningElsewhere == nil && model != nil && !isLocked
    }

    var question: ToolUse? {
        guard let thread, !isShowingRunningThread else { return nil }
        return AgentSession.pendingQuestion(in: thread.messages)
    }

    var plan: [PlanItem] { Self.plan(in: thread?.messages ?? []) }

    static func plan(in messages: [AgentMessage]) -> [PlanItem] {
        let call = messages.reversed().lazy.compactMap { $0.toolUses.last { $0.name == "update_plan" } }.first
        return call.map { PlanItem.items(from: $0.input) } ?? []
    }

    var canUndoRun: Bool {
        guard !isRunning, !isLocked, let thread, let id = thread.runStartCheckpoint,
            let checkpoint = thread.checkpoints.first(where: { $0.id == id })
        else { return false }
        if let folder = project.folder {
            return folder.differs(from: checkpoint, after: thread.fileChanges ?? [])
        }
        return checkpoint.text != project.projectText
    }

    /// Puts the code back as it was before the last run, and says so in the conversation.
    func undoRun() {
        guard !isRunning, !isLocked, var local = thread, let id = local.runStartCheckpoint,
            let checkpoint = local.checkpoints.first(where: { $0.id == id })
        else { return }
        var said = String(localized: "Run undone. The code is back as it was before it.")
        if let folder = project.folder {
            var made = local.fileChanges ?? []
            let result = folder.restore(checkpoint, undoing: made)
            made += result.made
            local.fileChanges = made
            if !result.skipped.isEmpty {
                said = String(
                    localized:
                        "Run undone, except for files changed since: \(result.skipped.joined(separator: ", "))"
                )
            }
        } else {
            project.replaceProject(with: checkpoint.text)
        }
        // For the user only: the model sees that the file changed.
        local.messages.append(
            AgentMessage(role: .user, content: [ContentBlock.text(said)], kind: .systemNote)
        )
        local.runStartCheckpoint = nil
        thread = local
        guard let cache, let client else { return }
        cache.save(local)
        Task {
            var sent = local
            // Offline, it goes up with whatever is sent next.
            try? await ThreadSync(client: client, cache: cache).push(&sent, runID: nil)
            if thread == local { thread = sent }
        }
    }

    // MARK: Server

    private var client: AgentClient? {
        guard let server = AccountPage.url else { return nil }
        let account = account
        return AgentClient(server: server) { fresh in await account.accessToken(forceRefresh: fresh) }
    }

    private var cache: ThreadCache? {
        guard let user = account.userID, let server = AccountPage.url else { return nil }
        return ThreadCache(account: "\(server.absoluteString) \(user)")
    }

    func image(_ id: String) -> NSImage? {
        cache?.image(id).flatMap(NSImage.init(data:))
    }

    /// Whose conversations are in memory.
    @ObservationIgnored private var owner: String?

    /// Forgets what was shown for whoever was logged in before. The panel goes away
    /// at logout, so this is checked when it comes back, not watched for.
    func adoptAccount() async {
        if owner != account.userID {
            owner = account.userID
            stop()
            newChat()
            threads = []
            models = []
            draft = ""
            attachments = []
            search = ""
        }
        await loadModels()
        await loadSubscription()
    }

    /// Asks the server what the account may use. Top-ups count as much as a
    /// subscription does, as the server allows calls for both.
    func loadSubscription() async {
        guard account.isLoggedIn, let client else {
            hasAccess = nil
            return
        }
        hasAccess = (try? await client.usage()).map { $0.isSubscribed || $0.topUpBalanceUSD > 0 }
    }

    func loadModels() async {
        guard account.isLoggedIn, let client else { return }
        do {
            let answer = try await client.json("GET", "models")
            models = (answer["models"]?.arrayValue ?? []).compactMap(AgentModelInfo.init(wire:))
            defaultModelID = answer["default"]?.stringValue ?? models.first?.id ?? ""
            if model == nil { modelID = preferredModelID }
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }

    // MARK: Conversations

    /// Nothing is made until the first message is sent.
    func newChat() {
        thread = nil
        modelID = preferredModelID
        failure = nil
    }

    func open(_ id: String) async {
        failure = nil
        if id == runningThreadID, let session {
            thread = session.thread
            return
        }
        guard let cache, let client else { return }
        var local =
            cache.load(id)
            ?? threads.first { $0.id == id }.map { LocalThread(summary: $0, isOnServer: true) }
        guard local != nil else { return }
        thread = local
        modelID = local!.summary.model
        do {
            let sync = ThreadSync(client: client, cache: cache)
            // What was written offline goes up before the rest comes down.
            if local!.isOnServer, local!.messages.contains(where: { $0.seq == nil }) {
                try await sync.push(&local!, runID: nil)
            }
            try await sync.pull(&local!)
            if thread?.summary.id == id { thread = local }
        } catch {
            if thread?.summary.id == id { failure = error.localizedDescription }
        }
    }

    func refreshThreads(more: Bool = false) async {
        guard account.isLoggedIn, let client, let cache else { return }
        var query = [URLQueryItem(name: "state", value: showsArchived ? "archived" : "active")]
        if !search.isEmpty { query.append(URLQueryItem(name: "q", value: search)) }
        if more {
            guard let nextCursor else { return }
            query.append(URLQueryItem(name: "cursor", value: nextCursor))
        }
        do {
            let answer = try await client.json("GET", "threads", query: query)
            let page = (answer["threads"]?.arrayValue ?? []).compactMap(ThreadSummary.init(wire:))
            threads = more ? threads + page.filter { new in !threads.contains { $0.id == new.id } } : page
            nextCursor = answer["next_cursor"]?.stringValue
        } catch {
            // Offline: what is on this Mac.
            nextCursor = nil
            threads = cache.all()
                .filter { local in
                    local.summary.isArchived == showsArchived
                        && (search.isEmpty
                            || local.summary.displayTitle.localizedCaseInsensitiveContains(search))
                }
                .map(\.summary)
                .sorted { $0.updatedAt > $1.updatedAt }
        }
    }

    private func patch(_ summary: ThreadSummary, _ changes: [String: JSONValue]) async {
        guard let client else { return }
        var body = changes
        body["expected_version"] = .int(summary.version)
        do {
            let answer = try await client.json("PATCH", "threads/\(summary.id)", body: .object(body))
            guard var updated = ThreadSummary(wire: answer) else { return }
            updated.fileID = updated.fileID ?? summary.fileID
            if var local = cache?.load(summary.id) {
                local.summary = updated
                cache?.save(local)
            }
            if thread?.summary.id == summary.id { thread?.summary = updated }
        } catch {
            failure = error.localizedDescription
        }
        await refreshThreads()
    }

    func rename(_ summary: ThreadSummary, to title: String) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { await patch(summary, ["title": .string(title)]) }
    }

    func setPinned(_ summary: ThreadSummary, _ pinned: Bool) async {
        await patch(summary, ["pinned": .bool(pinned)])
    }

    func setArchived(_ summary: ThreadSummary, _ archived: Bool) async {
        await patch(summary, ["archived": .bool(archived)])
    }

    func delete(_ summary: ThreadSummary) async {
        guard let client, summary.id != runningThreadID else { return }
        do {
            try await client.send("DELETE", "threads/\(summary.id)")
        } catch AgentClient.Failure.server(404, _) {
            // It never reached the server, or is gone already.
        } catch {
            failure = error.localizedDescription
            return
        }
        cache?.delete(summary.id)
        threads.removeAll { $0.id == summary.id }
        if thread?.summary.id == summary.id { newChat() }
    }

    // MARK: Markup

    var hasMarkup: Bool { viewer?.hasMarkup == true }

    /// Turns the pen on, for a question that asks for it.
    func startMarkup() {
        guard !isLocked else { return }
        viewer?.isMarkingUp = true
    }

    func clearMarkup() {
        viewer?.clearMarkup()
    }

    /// What is drawn, which goes with whatever is sent next; the pen is then put away.
    private func takeMarkup() -> MarkupCapture? {
        guard let viewer, viewer.hasMarkup, let capture = viewer.captureMarkup() else { return nil }
        viewer.isMarkingUp = false
        viewer.clearMarkup()
        return capture
    }

    func sendMarkup() {
        guard canSend, let capture = takeMarkup() else { return }
        start(.markup(capture))
    }

    func skipMarkup() {
        guard canSend else { return }
        viewer?.isMarkingUp = false
        clearMarkup()
        start(.markup(nil))
    }

    // MARK: Runs

    func send() {
        var text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend, !text.isEmpty || hasMarkup else { return }
        let markup = takeMarkup()
        // A drawing can speak for itself.
        if text.isEmpty { text = String(localized: "See what I marked on the model.") }
        let input = AgentSession.Input.message(
            text,
            images: attachments.filter { $0.documentName == nil }.map(\.data),
            markup: markup,
            documents: attachments.compactMap { attachment in
                attachment.documentName.map { AttachedDocument(name: $0, data: attachment.data) }
            }
        )
        draft = ""
        attachments = []
        start(input)
    }

    /// Asks for problems to be fixed, always with Haiku, leaving the draft and the
    /// user's choice of model alone. It starts a new conversation if the one shown
    /// cannot be written to.
    func askToFix(_ problems: [Problem]) async {
        guard account.isLoggedIn, !isRunning else { return }
        let file = fileID
        // The panel may never have been shown, with no models loaded yet.
        await adoptAccount()
        // What is asked is about the file that was in front.
        guard fileID == file, !isRunning else { return }
        if isFromOtherFile || runningElsewhere != nil { newChat() }
        guard let haiku = models.first(where: { $0.id.contains("haiku") }) else {
            // A list that would not load has already said why.
            if !models.isEmpty { failure = String(localized: "Haiku is not available.") }
            return
        }
        // The picker is to show what the conversation is now using.
        modelID = haiku.id
        guard canSend else { return }
        start(.message(Problem.fixRequest(for: problems), images: []))
    }

    /// Puts a request of the app's own making to the assistant, in the conversation
    /// shown if it can be written to. `false` if it could not be sent.
    func ask(_ text: String) async -> Bool {
        guard account.isLoggedIn, !isRunning else { return false }
        let file = fileID
        await adoptAccount()
        guard fileID == file, !isRunning else { return false }
        if isFromOtherFile || runningElsewhere != nil { newChat() }
        guard canSend else { return false }
        start(.message(text, images: []))
        return true
    }

    /// The usage alert the conversation shown ends with, if it does.
    var usageLimitNoteID: String? {
        guard let last = thread?.messages.last, last.kind == .systemNote,
            last.content.contains(where: { $0["reason"]?.stringValue == ContentBlock.usageLimit })
        else { return nil }
        return last.id
    }

    func canActOnUsageLimit(_ noteID: String) -> Bool {
        !isRunning && !isLocked && usageLimitNoteID == noteID
    }

    func closedTopUp() {
        toppedUpNoteID = usageLimitNoteID
    }

    func sendAgain() {
        guard canSend, usageLimitNoteID != nil else { return }
        start(.retry)
    }

    func answer(_ answers: JSONValue) {
        guard canSend else { return }
        start(.answers(["answers": answers]))
    }

    func stop() {
        task?.cancel()
    }

    func attach(contentsOf url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            failure = String(localized: "\(url.lastPathComponent) couldn't be read.")
            return
        }
        attach(data, named: url.lastPathComponent)
    }

    /// Takes a picture or a PDF for the next message.
    func attach(_ data: Data, named name: String) {
        guard !isLocked else { return }
        guard attachments.count < 4 else {
            failure = String(localized: "Four attachments is the most one message takes.")
            return
        }
        if AttachedDocument.isPDF(data) {
            guard data.count <= AttachedDocument.maximumBytes else {
                failure = String(localized: "\(name) is over 8 MB, which is too large to attach.")
                return
            }
            attachments.append(Attachment(data: data, documentName: name))
        } else if let png = AgentRenderer.attachment(data) {
            attachments.append(Attachment(data: png))
        } else {
            failure = String(localized: "\(name) is not a picture or a PDF.")
            return
        }
        failure = nil
    }

    private func start(_ input: AgentSession.Input) {
        guard let client, let cache, let model, let prompt = Self.resource("AgentSystemPrompt", "md"),
            let tools = Self.resource("AgentTools", "json")
                .flatMap({ try? JSONValue.parse(Data($0.utf8)).arrayValue })
        else { return }
        var local =
            thread
            ?? LocalThread(
                summary: ThreadSummary(
                    id: UUID().uuidString.lowercased(),
                    model: model.id,
                    thinkingLevel: "standard"
                )
            )
        // A conversation belongs to the file it is first used on.
        local.summary.fileID = local.summary.fileID ?? fileID
        let begun = local
        let compiler = CompilerAccess.backend() as? OpenSCADBackend
        let executor = AgentTools(
            project: project,
            compiler: compiler.map { AgentCompiler(executable: $0.executable) },
            renderer: AgentRenderer(),
            cache: cache,
            checkpoints: local.checkpoints,
            changes: local.fileChanges ?? [],
            plan: Self.plan(in: local.messages)
        )
        executor.onRewrite = onRewrite
        let setup = AgentSession.Setup(
            model: model,
            system: prompt,
            tools: tools
        )
        let session = AgentSession(
            thread: local,
            backend: ServerBackend(client: client, sync: ThreadSync(client: client, cache: cache)),
            tools: executor,
            project: project,
            cache: cache,
            setup: setup
        )
        let id = local.summary.id
        thread = local
        runningThreadID = id
        runningFileID = begun.summary.fileID
        runningProject = project
        run = Run(threadID: id, started: .now)
        self.session = session
        failure = nil
        session.onChange = { [weak self] changed in
            if self?.thread?.summary.id == id { self?.thread = changed }
        }
        session.onStream = { [weak self] in self?.streaming = $0 }
        session.onStatus = { [weak self] in self?.status = $0 }

        task = Task { [weak self] in
            var failure: String?
            do {
                try await session.run(input)
            } catch {
                failure = error.localizedDescription
            }
            guard let self else { return }
            // A message that never left goes back to where it was typed.
            if failure != nil, session.thread.messages.count == begun.messages.count,
                case .message(let text, let images, _, let documents) = input, self.draft.isEmpty
            {
                self.draft = text
                self.attachments =
                    images.map { Attachment(data: $0) }
                    + documents.map { Attachment(data: $0.data, documentName: $0.name) }
            }
            self.runningThreadID = nil
            self.runningFileID = nil
            self.runningProject = nil
            self.run?.ended = .now
            self.session = nil
            self.streaming = nil
            self.status = nil
            if self.thread?.summary.id == id {
                self.thread = session.thread
                self.failure = failure
            }
            // A request to mark something up turns the pen on.
            if self.thread?.summary.id == id, self.question?.name == "request_markup" { self.startMarkup() }
            await self.refreshThreads()
            // The server names a conversation just after its first answer.
            if session.thread.summary.title == nil {
                try? await Task.sleep(for: .seconds(3))
                await self.adoptTitle(of: id)
            }
        }
    }

    private func adoptTitle(of id: String) async {
        guard let client,
            let answer = try? await client.json(
                "GET",
                "threads/\(id)",
                query: [.init(name: "limit", value: "1")]
            ),
            let title = answer["thread"]?["title"]?.stringValue
        else { return }
        if var local = cache?.load(id) {
            local.summary.title = title
            cache?.save(local)
        }
        if thread?.summary.id == id { thread?.summary.title = title }
    }

    private static func resource(_ name: String, _ type: String) -> String? {
        Bundle.main.url(forResource: name, withExtension: type)
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }
}
