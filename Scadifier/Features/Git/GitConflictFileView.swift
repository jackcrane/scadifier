import SwiftUI

/// One conflicted file: each difference with its choice, and what they add up to.
struct GitConflictFileView: View {
    let workspace: Workspace
    let git: GitModel
    let change: GitSnapshot.Change
    let names: (ours: String, theirs: String)

    @State private var text: String?
    @State private var isRead = false
    @State private var isShowingModels = false

    private var url: URL { git.repository.root.appending(path: change.path) }
    private var isModel: Bool { (change.path as NSString).pathExtension.lowercased() == "scad" }
    private var hasUnsavedChanges: Bool {
        workspace.unsavedProjectTabs.contains { $0.isFile(at: url) }
    }
    private var canChange: Bool { workspace.canChangeFilesWithGit && !hasUnsavedChanges }

    private var conflict: GitConflictText { GitConflictText(text ?? "") }

    private var choices: [Int: GitConflictText.Choice] {
        let draft = git.drafts[change.path]
        return draft?.text == text ? draft?.choices ?? [:] : [:]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            title
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task(id: git.generation) {
            text = try? String(contentsOf: url, encoding: .utf8)
            isRead = true
        }
    }

    private var title: some View {
        HStack(spacing: 8) {
            Text(change.path)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.head)
            Spacer(minLength: 0)
            if isModel, !conflict.blocks.isEmpty {
                Picker("Show", selection: $isShowingModels) {
                    Text("Visual").tag(true)
                    Text("Code").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            Button("Open in Editor") {
                workspace.open(url)
                workspace.showEditor()
            }
            .disabled(!FileManager.default.fileExists(atPath: url.path))
        }
        .controlSize(.small)
        .padding(10)
    }

    @ViewBuilder private var content: some View {
        if change.isMissingInOurs || change.isMissingInTheirs {
            wholeFile(
                change.isMissingInOurs && change.isMissingInTheirs
                    ? "Deleted or renamed by both."
                    : change.isMissingInOurs
                        ? "Deleted in current, modified in incoming."
                        : "Modified in current, deleted in incoming."
            )
        } else if !isRead {
            ProgressView()
                .controlSize(.small)
        } else if text == nil {
            wholeFile("A binary file: accept one side.")
        } else if conflict.blocks.isEmpty {
            edited
        } else {
            differences
        }
    }

    /// For what can only be taken or left as a whole.
    private func wholeFile(_ explanation: LocalizedStringKey) -> some View {
        VStack(spacing: 12) {
            Text(explanation)
                .multilineTextAlignment(.center)
            HStack {
                Button(change.isMissingInOurs ? "Accept Deletion" : "Accept Current") {
                    workspace.gitResolve(change.path, .ours)
                }
                Button(change.isMissingInTheirs ? "Accept Deletion" : "Accept Incoming") {
                    workspace.gitResolve(change.path, .theirs)
                }
            }
            .disabled(!canChange)
        }
        .padding()
    }

    private var edited: some View {
        VStack(spacing: 12) {
            Text("No conflict markers are left in this file.")
            Button("Mark Resolved") { workspace.gitResolve(change.path, .resolved) }
                .buttonStyle(.borderedProminent)
                .disabled(!canChange)
        }
        .padding()
    }

    @ViewBuilder private var differences: some View {
        let conflict = conflict
        let blocks = conflict.blocks
        let decided = choices.count
        VStack(spacing: 0) {
            if hasUnsavedChanges {
                Text("This file has unsaved changes. Save it (⌘S) to carry on here.")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .padding(6)
            }
            if isShowingModels, isModel {
                GitConflictPreview(git: git, path: change.path, result: conflict.resolved(choices))
                    .frame(minHeight: 180)
                Divider()
            }
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { number, block in
                        GitBlockView(
                            number: number,
                            total: blocks.count,
                            block: block,
                            context: conflict.context(before: number),
                            names: names,
                            choice: choices[number]
                        ) {
                            choose($0, for: number)
                        }
                    }
                }
                .padding(10)
            }
            Divider()
            HStack(spacing: 8) {
                Button("Accept All Current") { chooseAll(.ours, blocks.count) }
                Button("Accept All Incoming") { chooseAll(.theirs, blocks.count) }
                Spacer()
                Text("\(decided) of \(blocks.count) resolved")
                    .foregroundStyle(.secondary)
                Button("Save & Stage") {
                    workspace.gitResolve(change.path, text: conflict.resolved(choices))
                }
                .buttonStyle(.borderedProminent)
                .disabled(decided < blocks.count || !canChange)
            }
            .controlSize(.small)
            .padding(10)
        }
    }

    private func choose(_ choice: GitConflictText.Choice?, for number: Int) {
        guard let text else { return }
        var draft =
            git.drafts[change.path].flatMap { $0.text == text ? $0 : nil }
            ?? GitConflictDraft(text: text)
        draft.choices[number] = choice
        git.drafts[change.path] = draft
    }

    private func chooseAll(_ choice: GitConflictText.Choice, _ count: Int) {
        for number in 0..<count {
            choose(choice, for: number)
        }
    }
}
