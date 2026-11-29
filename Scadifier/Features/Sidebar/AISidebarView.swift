import SwiftUI

/// The sidebar's AI panel: a conversation with the modeling assistant.
struct AISidebarView: View {
    @Bindable var model: AgentModel

    @State private var showsHistory = false
    @State private var isRenaming = false
    @State private var title = ""
    @State private var isConfirmingNewChat = false
    @AppStorage(PreferenceKey.agentShowsCost) private var showsCost = true
    @AppStorage(PreferenceKey.agentSawNotice) private var sawNotice = false

    private static let examples: [String] = [
        String(localized: "A wall-mounted headphone hook, 40 mm wide, that holds 300 g"),
        String(localized: "A box 80 × 50 × 30 mm with a lid and 2 mm walls"),
        String(localized: "A 30 mm cube with a 10 mm hole through the middle"),
        String(localized: "Round the vertical corners of this model"),
    ]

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

    private var panel: some View {
        VStack(spacing: 6) {
            header
            if model.isShowingRunningThread, !model.plan.isEmpty { planList }
            if let device = model.runningElsewhere {
                banner("Running on \(device)")
            } else if model.isRunning, !model.isShowingRunningThread {
                banner("Another conversation is running.")
                Button("Stop Current Run") { model.stop() }.controlSize(.small)
            }
            transcript
            if let failure = model.failure {
                Text(failure)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            ComposerView(model: model)
            statusLine
        }
        .padding([.horizontal, .bottom], 8)
        .task(id: model.account.userID) {
            await model.adoptAccount()
        }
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
            HStack(spacing: 4) {
                Picker("Model", selection: $model.modelID) {
                    ForEach(model.models) { info in
                        Text("\(info.name) · \(info.hint)").tag(info.id)
                    }
                }
                if let info = model.model, info.thinkingLevels.count > 1 {
                    Picker("Thinking", selection: $model.thinkingLevel) {
                        if info.thinkingLevels["off"] != nil { Text("Off").tag("off") }
                        Text("Standard").tag("standard")
                        Text("Deep").tag("deep")
                    }
                    .fixedSize()
                }
            }
            .labelsHidden()
            .controlSize(.small)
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
            .font(.caption)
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

    private var transcript: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if let thread = model.thread {
                        let items = TranscriptItem.items(from: thread.messages)
                        ForEach(items) { item in
                            TranscriptRowView(item: item, model: model, isLast: item.id == items.last?.id)
                        }
                    } else {
                        empty
                    }
                    if model.isShowingRunningThread { live }
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let text = blocks[index]["text"]?.stringValue {
                Text(TranscriptRowView.markdown(text))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        HStack(spacing: 5) {
            ProgressView().controlSize(.mini)
            Text(model.status == "retrying" ? "Retrying…" : "Working…")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !sawNotice {
                Text(
                    "Your code, pictures of your model and your conversations are stored with your account and sent to the AI provider through Scadifier’s servers."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                Button("OK") { sawNotice = true }.controlSize(.small)
            }
            Text("Try asking for:").font(.caption).foregroundStyle(.secondary)
            ForEach(Self.examples, id: \.self) { example in
                Button {
                    model.draft = example
                } label: {
                    Text(example)
                        .font(.callout)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder private var statusLine: some View {
        let total = model.thread?.summary.costMicroUSD ?? 0
        HStack(spacing: 8) {
            if model.progress.inputTokens > 0 {
                Text(
                    "\((model.progress.inputTokens + model.progress.outputTokens).formatted(.number.notation(.compactName))) tokens"
                )
                if let window = model.model?.contextWindow {
                    Text(
                        "context \(Double(model.progress.contextTokens) / Double(window), format: .percent.precision(.fractionLength(0)))"
                    )
                }
            }
            if showsCost, total > 0 {
                Text("est. \(Double(total) / 1_000_000, format: .currency(code: "USD"))")
            }
            Spacer(minLength: 0)
            if model.canUndoRun {
                Button("Undo Run") { model.undoRun() }.buttonStyle(.link)
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}

#Preview {
    AISidebarView(model: AgentModel(project: EditorController(text: SampleDocument.text)))
        .frame(width: 280, height: 500)
}
