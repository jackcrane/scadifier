import SwiftUI

/// The sidebar's AI panel: a conversation with the modeling assistant.
struct AISidebarView: View {
    @Bindable var model: AgentModel

    @State private var showsHistory = false
    @State private var isRenaming = false
    @State private var title = ""
    @State private var isConfirmingNewChat = false
    @AppStorage(PreferenceKey.agentShowsCost) private var showsCost = true

    var body: some View {
        if model.account.isLoggedIn {
            panel
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Log in to use the assistant.").foregroundStyle(.secondary)
                SettingsLink { Text("Open Settings…") }
            }
            .padding(.horizontal, 12)
        }
    }

    /// The conversation fills the panel and scrolls under the bars at both ends.
    private var panel: some View {
        transcript
            .safeAreaInset(edge: .top, spacing: 0) { topBar }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
            .task(id: model.account.userID) {
                await model.adoptAccount()
            }
    }

    private var topBar: some View {
        VStack(spacing: 6) {
            header
            if model.isShowingRunningThread, !model.plan.isEmpty { planList }
            if let device = model.runningElsewhere {
                banner("Running on \(device)")
            } else if model.isRunning, !model.isShowingRunningThread {
                banner("Another conversation is running.")
                Button("Stop Current Run") { model.stop() }.controlSize(.small)
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
        .frostedBar([])
    }

    private var bottomBar: some View {
        VStack(spacing: 6) {
            if let failure = model.failure {
                Text(failure)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            runLine
            ComposerView(model: model)
        }
        .padding([.horizontal, .bottom], 8)
        .padding(.top, 6)
        .frostedBar(.bottom)
    }

    private func banner(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.caption)
            .padding(6)
            .frame(maxWidth: .infinity)
            .background(.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
    }

    private var header: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Button {
                    title = model.thread?.summary.displayTitle ?? ""
                    isRenaming = true
                } label: {
                    Text(model.thread?.summary.displayTitle ?? String(localized: "New conversation"))
                        .font(.headline)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .disabled(model.thread?.isOnServer != true)
                .help("Rename")
                Spacer(minLength: 4)
                Button("History", systemImage: "clock.arrow.circlepath") { showsHistory = true }
                    .popover(isPresented: $showsHistory) {
                        ThreadHistoryView(model: model) { showsHistory = false }
                    }
                Button("New Chat", systemImage: "square.and.pencil") {
                    if model.isRunning { isConfirmingNewChat = true } else { model.newChat() }
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
        .alert("Rename Conversation", isPresented: $isRenaming) {
            TextField("Title", text: $title)
            Button("Rename") {
                if let summary = model.thread?.summary { Task { await model.rename(summary, to: title) } }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("A run is in progress.", isPresented: $isConfirmingNewChat) {
            Button("Stop and Start New Chat") {
                model.stop()
                model.newChat()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var planList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(model.plan) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: Self.symbol(for: item.status))
                            .accessibilityLabel(item.status)
                        Text(item.text)
                            .fontWeight(item.isRequirement ? .medium : .regular)
                            .strikethrough(item.status == "dropped")
                    }
                }
            }
            .font(ChatStyle.detail)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 110)
        .fixedSize(horizontal: false, vertical: true)
        .padding(8)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    private static func symbol(for status: String) -> String {
        switch status {
        case "done": "checkmark.circle.fill"
        case "in_progress": "circle.dotted"
        case "dropped": "minus.circle"
        default: "circle"
        }
    }

    private static func space(above index: Int, in items: [TranscriptItem]) -> CGFloat {
        guard index > 0 else { return 0 }
        if case .tool = items[index].content, case .tool = items[index - 1].content {
            return ChatStyle.stepGap
        }
        return ChatStyle.gap
    }

    private var transcript: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let thread = model.thread {
                        let items = TranscriptItem.items(from: thread.messages)
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            TranscriptRowView(item: item, model: model)
                                .padding(.top, Self.space(above: index, in: items))
                        }
                    }
                    if model.canUndoRun {
                        Button("Undo run") { model.undoRun() }
                            .buttonStyle(.plain)
                            .font(ChatStyle.detail)
                            .foregroundStyle(.secondary)
                            .pointerStyle(.link)
                            .help("Put the code back as it was before the last run")
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(.top, 4)
                    }
                    if model.isShowingRunningThread {
                        VStack(alignment: .leading, spacing: ChatStyle.gap) { live }
                            .padding(.top, ChatStyle.gap)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
            }
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .onChange(of: model.thread?.messages.count) { scroll.scrollTo("end") }
            .onChange(of: model.streaming?.content) { scroll.scrollTo("end") }
        }
    }

    /// The message as it arrives.
    @ViewBuilder private var live: some View {
        let blocks = model.streaming?.content ?? []
        ForEach(blocks.indices, id: \.self) { index in
            if let call = ToolUse(blocks[index]) {
                Label(call.name, systemImage: "wrench.and.screwdriver")
                    .font(ChatStyle.detail)
                    .foregroundStyle(.secondary)
            } else if let text = blocks[index]["text"]?.stringValue {
                Text(TranscriptRowView.markdown(text))
                    .font(ChatStyle.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        HStack(spacing: 5) {
            ProgressView().controlSize(.mini)
            Text(model.status == "retrying" ? "Retrying…" : "Working…")
        }
        .font(ChatStyle.detail)
        .foregroundStyle(.secondary)
    }

    /// How long the last prompt took, ticking while it runs, then what the whole
    /// conversation has used and cost.
    @ViewBuilder private var runLine: some View {
        if let summary = model.thread?.summary {
            let run = model.run.flatMap { $0.threadID == summary.id ? $0 : nil }
            if run != nil || (summary.tokens ?? 0) > 0 {
                TimelineView(.periodic(from: run?.started ?? .now, by: 1)) { context in
                    Text(line(for: summary, run: run, now: context.date))
                        .font(ChatStyle.detail.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func line(for summary: ThreadSummary, run: AgentModel.Run?, now: Date) -> String {
        var parts: [String] = []
        if let run {
            let seconds = Int((run.ended ?? now).timeIntervalSince(run.started))
            parts.append(Duration.seconds(max(seconds, 0)).formatted(.time(pattern: .minuteSecond)))
        }
        let tokens = (summary.tokens ?? 0).formatted(.number.notation(.compactName))
        parts.append(String(localized: "\(tokens) tokens"))
        if showsCost, summary.costMicroUSD > 0 {
            let cost = (Double(summary.costMicroUSD) / 1_000_000).formatted(.currency(code: "USD"))
            parts.append(String(localized: "est. \(cost)"))
        }
        return parts.joined(separator: " · ")
    }
}

#Preview {
    AISidebarView(model: AgentModel(project: EditorController(text: SampleDocument.text)))
        .frame(width: 280, height: 500)
}
