import SwiftUI

/// The files of a diff and the lines that changed in each.
struct GitPatchView: View {
    let patch: GitPatch
    /// Opens a file in the editor.
    let open: (String) -> Void

    /// Lines shown before the rest are left out, to keep the view quick.
    private static let maximumLines = 5_000

    @AppStorage(PreferenceKey.textSize) private var textSize = TextSize.standard

    private let theme = EditorTheme.scadifier

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                ForEach(shown) { file in
                    Section {
                        content(of: file)
                    } header: {
                        header(file)
                    }
                }
                if shown.count < patch.files.count {
                    note("\(patch.files.count - shown.count) more files are too long to show here.")
                }
            }
        }
        .textSelection(.enabled)
        .background(theme.background.color)
    }

    private var shown: [GitPatch.File] {
        var lines = 0
        var files: [GitPatch.File] = []
        for file in patch.files {
            lines += file.hunks.reduce(0) { $0 + $1.lines.count }
            if lines > Self.maximumLines, !files.isEmpty { break }
            files.append(file)
        }
        return files
    }

    private var font: Font { .system(size: CGFloat(TextSize.clamped(textSize)), design: .monospaced) }

    private func header(_ file: GitPatch.File) -> some View {
        HStack(spacing: 6) {
            Text(file.original.map { "\($0) → \(file.path)" } ?? file.path)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.head)
            if file.isNew { Text("New").foregroundStyle(.secondary) }
            if file.isDeleted { Text("Deleted").foregroundStyle(.secondary) }
            Spacer(minLength: 8)
            Text(verbatim: "+\(file.added)").foregroundStyle(.green)
            Text(verbatim: "−\(file.removed)").foregroundStyle(.red)
            if !file.isDeleted {
                Button("Open") { open(file.path) }
                    .controlSize(.small)
            }
        }
        .font(.system(size: 11))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.sidebarGray)
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(10)
    }

    @ViewBuilder private func content(of file: GitPatch.File) -> some View {
        if file.isBinary {
            note("A binary file: its contents can't be compared here.")
        } else if file.hunks.isEmpty {
            note("No changes to its text.")
        } else if file.hunks.reduce(0, { $0 + $1.lines.count }) > Self.maximumLines {
            note("Too long to show here.")
        } else {
            ForEach(Array(file.hunks.enumerated()), id: \.offset) { _, hunk in
                Text(verbatim: hunk.header)
                    .font(font)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.05))
                ForEach(Array(hunk.lines.enumerated()), id: \.offset) { _, line in
                    row(line)
                }
            }
        }
    }

    private func row(_ line: GitPatch.Line) -> some View {
        HStack(alignment: .top, spacing: 0) {
            number(line.old)
            number(line.new)
            Text(verbatim: marker(line.kind))
                .frame(width: 16)
            text(line.text)
        }
        .font(font)
        .background(tint(line.kind))
    }

    private func number(_ value: Int?) -> some View {
        Text(verbatim: value.map(String.init) ?? "")
            .foregroundStyle(theme.gutterText.color)
            .frame(width: 44, alignment: .trailing)
            .padding(.trailing, 4)
    }

    private func text(_ value: String) -> some View {
        // An empty line still takes up its height.
        Text(verbatim: value.isEmpty ? " " : value)
            .foregroundStyle(theme.text.color)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func marker(_ kind: GitPatch.Line.Kind) -> String {
        switch kind {
        case .added: "+"
        case .removed: "−"
        case .context: " "
        }
    }

    private func tint(_ kind: GitPatch.Line.Kind) -> Color {
        switch kind {
        case .added: .green.opacity(0.16)
        case .removed: .red.opacity(0.16)
        case .context: .clear
        }
    }
}
