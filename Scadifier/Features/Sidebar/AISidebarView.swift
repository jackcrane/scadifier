import SwiftUI

/// The sidebar's AI panel: a conversation with the modeling assistant.
struct AISidebarView: View {
    @Bindable var model: AgentModel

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
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
            .task(id: model.account.userID) {
                await model.adoptAccount()
            }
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
            .withoutScrollEdgeEffect()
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
