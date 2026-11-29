import SwiftUI

/// Earlier conversations: search, open, rename, pin, archive and delete.
struct ThreadHistoryView: View {
    @Bindable var model: AgentModel
    let close: () -> Void

    @State private var selection: String?
    @State private var renaming: ThreadSummary?
    @State private var title = ""
    @State private var deleting: ThreadSummary?
    @AppStorage(PreferenceKey.agentShowsCost) private var showsCost = true

    var body: some View {
        VStack(spacing: 0) {
            search
            Divider()
            if model.threads.isEmpty {
                Text(model.showsArchived ? "Nothing archived." : "No conversations yet.")
                    .font(ChatStyle.detail)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list
            }
            Divider()
            Button(model.showsArchived ? "Back to conversations" : "Show archived") {
                model.showsArchived.toggle()
            }
            .buttonStyle(.plain)
            .font(ChatStyle.detail)
            .foregroundStyle(.secondary)
            .padding(.vertical, 7)
        }
        .frame(width: 300, height: 360)
        .task(id: "\(model.showsArchived) \(model.search)") {
            // Wait for typing to pause.
            try? await Task.sleep(for: .milliseconds(model.search.isEmpty ? 0 : 300))
            if !Task.isCancelled { await model.refreshThreads() }
        }
        .alert("Rename Conversation", isPresented: isPresent($renaming), presenting: renaming) { thread in
            TextField("Title", text: $title)
            Button("Rename") { Task { await model.rename(thread, to: title) } }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete Conversation?", isPresented: isPresent($deleting), presenting: deleting) { thread in
            Button("Delete", role: .destructive) { Task { await model.delete(thread) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This permanently deletes the conversation and its images.")
        }
    }

    private var search: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search", text: $model.search)
                .textFieldStyle(.plain)
        }
        .font(ChatStyle.body)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var list: some View {
        List(selection: $selection) {
            // Headings are plain rows: section headers draw a bar of their own.
            ForEach(Self.groups(model.threads), id: \.title) { group in
                Text(group.title)
                    .font(ChatStyle.heading)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                    .listRowSeparator(.hidden)
                    .selectionDisabled()
                    .accessibilityAddTraits(.isHeader)
                ForEach(group.threads) { thread in
                    row(thread).listRowSeparator(.hidden)
                }
            }
            if model.nextCursor != nil {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                    .task(id: model.nextCursor) { await model.refreshThreads(more: true) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .onDeleteCommand { deleting = model.threads.first { $0.id == selection } }
        .onKeyPress(.return) {
            guard let selection else { return .ignored }
            open(selection)
            return .handled
        }
    }

    private func isPresent<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }

    private func open(_ id: String) {
        close()
        Task { await model.open(id) }
    }

    private func row(_ thread: ThreadSummary) -> some View {
        Button {
            open(thread.id)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(thread.displayTitle)
                    .font(
                        .system(
                            size: 12,
                            weight: thread.id == model.thread?.summary.id ? .semibold : .regular
                        )
                    )
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(details(of: thread)).foregroundStyle(.secondary)
                    state(of: thread)
                }
                .font(ChatStyle.detail)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tag(thread.id)
        .help(thread.snippet ?? "")
        .contextMenu {
            Button("Rename…") {
                title = thread.displayTitle
                renaming = thread
            }
            Button(thread.isPinned ? "Unpin" : "Pin") {
                Task { await model.setPinned(thread, !thread.isPinned) }
            }
            Button(thread.isArchived ? "Unarchive" : "Archive") {
                Task { await model.setArchived(thread, !thread.isArchived) }
            }
            Divider()
            Button("Delete…", role: .destructive) { deleting = thread }
        }
    }

    private func details(of thread: ThreadSummary) -> String {
        var parts = [
            thread.updatedAt.formatted(.relative(presentation: .named)),
            model.models.first { $0.id == thread.model }?.name ?? thread.model,
        ]
        if showsCost, thread.costMicroUSD > 0 {
            parts.append((Double(thread.costMicroUSD) / 1_000_000).formatted(.currency(code: "USD")))
        }
        return parts.joined(separator: " · ")
    }

    /// Only what is out of the ordinary is marked, in words.
    @ViewBuilder private func state(of thread: ThreadSummary) -> some View {
        if thread.id == model.runningThreadID || thread.runState == "running" {
            Text("· Running").foregroundStyle(.tint)
        } else if thread.runState == "awaiting_user" {
            Text("· Needs your answer").foregroundStyle(.tint)
        } else if thread.lastOutcome == "unverified" {
            Text("· Unverified").foregroundStyle(.orange)
        } else if thread.lastOutcome == "error" || thread.lastOutcome == "interrupted" {
            Text("· Interrupted").foregroundStyle(.orange)
        }
    }

    static func groups(
        _ threads: [ThreadSummary],
        now: Date = .now,
        calendar: Calendar = .current
    ) -> [(title: String, threads: [ThreadSummary])] {
        let today = calendar.startOfDay(for: now)
        func daysAgo(_ date: Date) -> Int {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: today).day ?? 0
        }
        let buckets: [(String, (ThreadSummary) -> Bool)] = [
            (String(localized: "Pinned"), { $0.isPinned }),
            (String(localized: "Today"), { daysAgo($0.updatedAt) <= 0 }),
            (String(localized: "Yesterday"), { daysAgo($0.updatedAt) == 1 }),
            (String(localized: "Previous 7 Days"), { daysAgo($0.updatedAt) <= 7 }),
            (String(localized: "Earlier"), { _ in true }),
        ]
        var rest = threads
        return buckets.compactMap { title, belongs in
            let found = rest.filter(belongs)
            rest.removeAll(where: belongs)
            return found.isEmpty ? nil : (title, found)
        }
    }
}
