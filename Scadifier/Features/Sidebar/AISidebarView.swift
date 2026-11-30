import SwiftUI

/// The sidebar's AI panel: a conversation with the modeling assistant.
struct AISidebarView: View {
    @Bindable var model: AgentModel

    @AppStorage(PreferenceKey.agentShowsCost) private var showsCost = true
    /// Whether the conversation keeps to its end as it grows: until scrolled up.
    @State private var follows = true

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
        Group {
            if model.hasAccess == false {
                subscribe
            } else {
                transcript.safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
            }
        }
        .task(id: model.account.userID) {
            await model.adoptAccount()
        }
        .sheet(
            isPresented: $model.isSubscribing,
            onDismiss: { Task { await model.loadSubscription() } }
        ) {
            TopUpSheet(page: AccountPage.subscribeURL)
        }
        .sheet(
            isPresented: $model.isIncreasingLimit,
            onDismiss: model.closedTopUp,
            content: TopUpSheet.init
        )
    }

    /// What someone sees instead of the conversation until they subscribe.
    private var subscribe: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text("Subscribe to get access to the assistant.")
                .font(ChatStyle.body)
                .multilineTextAlignment(.center)
            Button("Subscribe for $5 a month") { model.isSubscribing = true }
                .controlSize(.regular)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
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

    private static func space(above index: Int, in items: [TranscriptItem]) -> CGFloat {
        guard index > 0 else { return 0 }
        if case .tool = items[index].content, case .tool = items[index - 1].content {
            return ChatStyle.stepGap
        }
        return ChatStyle.gap
    }

    private struct ScrollPosition: Equatable {
        var offset: CGFloat
        /// How much of the conversation is out of sight below.
        var below: CGFloat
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
            .onScrollGeometryChange(for: ScrollPosition.self) { geometry in
                ScrollPosition(
                    offset: geometry.contentOffset.y,
                    below: geometry.contentSize.height + geometry.contentInsets.bottom
                        - geometry.contentOffset.y - geometry.containerSize.height
                )
            } action: { old, new in
                if new.below < 24 {
                    follows = true
                } else if new.offset < old.offset - 0.5 {
                    follows = false
                }
            }
            // Another conversation, or a new prompt, starts at the end again.
            .onChange(of: model.thread?.summary.id) { follows = true }
            .onChange(of: model.runningThreadID) {
                if model.runningThreadID != nil {
                    follows = true
                    scroll.scrollTo("end")
                }
            }
            .onChange(of: model.thread?.messages.count) { if follows { scroll.scrollTo("end") } }
            .onChange(of: model.streaming?.content) { if follows { scroll.scrollTo("end") } }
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
