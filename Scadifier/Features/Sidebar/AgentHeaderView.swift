import SwiftUI

/// What sits under the tabs while the AI panel is shown: the conversation's title,
/// history, new chat, and the plan of a run under way.
struct AgentHeaderView: View {
    @Bindable var model: AgentModel

    @State private var showsHistory = false
    @State private var isRenaming = false
    @State private var title = ""
    @State private var isConfirmingNewChat = false

    var body: some View {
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
}
