import SwiftUI

/// One place the two sides differ, and the choice of what is to go there.
struct GitBlockView: View {
    let number: Int
    let total: Int
    let block: GitConflictText.Block
    let context: [String]
    let names: (ours: String, theirs: String)
    let choice: GitConflictText.Choice?
    let choose: (GitConflictText.Choice?) -> Void

    private let font = Font.system(size: 12, design: .monospaced)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Conflict \(number + 1) of \(total)")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if choice != nil {
                    Label("Resolved", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.system(size: 11))
                }
            }
            if !context.isEmpty {
                Text(verbatim: context.joined(separator: "\n"))
                    .font(font)
                    .foregroundStyle(.secondary)
                    .lineLimit(context.count)
            }
            HStack(alignment: .top, spacing: 8) {
                side("Current · \(names.ours)", block.ours, .blue, picked: choice == .ours || choice == .both)
                side(
                    "Incoming · \(names.theirs)",
                    block.theirs,
                    .purple,
                    picked: choice == .theirs || choice == .both
                )
            }
            .fixedSize(horizontal: false, vertical: true)
            buttons
            if case .custom(let text) = choice {
                editor(text)
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    private func side(_ title: String, _ lines: [String], _ color: Color, picked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
            Text(verbatim: lines.isEmpty ? String(localized: "(nothing)") : lines.joined(separator: "\n"))
                .font(font)
                .textSelection(.enabled)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(color.opacity(picked ? 0.18 : 0.07), in: RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6).strokeBorder(color.opacity(picked ? 0.9 : 0.2))
        }
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            button("Accept Current", .ours)
            button("Accept Incoming", .theirs)
            button("Accept Both", .both)
            Button("Edit") {
                choose(.custom((block.ours + block.theirs).joined(separator: "\n")))
            }
            if choice != nil {
                Button("Undo") { choose(nil) }
                    .buttonStyle(.link)
            }
        }
        .controlSize(.small)
    }

    private func button(_ title: LocalizedStringKey, _ value: GitConflictText.Choice) -> some View {
        Button {
            choose(value)
        } label: {
            HStack(spacing: 3) {
                if choice == value { Image(systemName: "checkmark") }
                Text(title)
            }
        }
    }

    private func editor(_ text: String) -> some View {
        TextEditor(
            text: Binding {
                text
            } set: {
                choose(.custom($0))
            }
        )
        .font(font)
        .frame(minHeight: 70)
        .overlay {
            RoundedRectangle(cornerRadius: 4).strokeBorder(.primary.opacity(0.15))
        }
    }
}
