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
        VStack(spacing: 6) {
            TextField("Search", text: $model.search)
                .textFieldStyle(.roundedBorder)
            Picker("Show", selection: $model.showsArchived) {
                Text("Active").tag(false)
                Text("Archived").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if model.threads.isEmpty {
                Text("No conversations.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $selection) {
                    ForEach(Self.groups(model.threads), id: \.title) { group in
                        Section(group.title) {
                            ForEach(group.threads) { row($0) }
                        }
                    }
                    if model.nextCursor != nil {
                        ProgressView()
                            .controlSize(.small)
                            .frame(maxWidth: .infinity)
                            .task(id: model.nextCursor) { await model.refreshThreads(more: true) }
                    }
                }
                .onDeleteCommand { deleting = model.threads.first { $0.id == selection } }
                .onKeyPress(.return) {
                    guard let selection else { return .ignored }
                    open(selection)
                    return .handled
                }
            }
        }
        .padding(10)
        .frame(width: 340, height: 420)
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
                HStack(spacing: 4) {
                    Text(thread.displayTitle).lineLimit(1)
                    Spacer()
                    state(of: thread)
                }
                if let snippet = thread.snippet {
                    Text(snippet).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: 4) {
                    Text(thread.updatedAt, format: .relative(presentation: .named))
                    Text(model.models.first { $0.id == thread.model }?.name ?? thread.model)
                    if showsCost, thread.costMicroUSD > 0 {
                        Text(
                            "est. \(Double(thread.costMicroUSD) / 1_000_000, format: .currency(code: "USD"))"
                        )
                    }
                }
                .font(.caption2)
                .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tag(thread.id)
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

    @ViewBuilder private func state(of thread: ThreadSummary) -> some View {
        if thread.id == model.runningThreadID || thread.runState == "running" {
            ProgressView().controlSize(.mini).accessibilityLabel("Running")
        } else if thread.runState == "awaiting_user" {
            Image(systemName: "questionmark.circle.fill")
                .foregroundStyle(.tint)
                .accessibilityLabel("Awaiting your answer")
        } else if ["error", "interrupted", "unverified"].contains(thread.lastOutcome) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .accessibilityLabel(thread.lastOutcome == "unverified" ? "Unverified" : "Failed")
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
